// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
public import Quake3Commands
public import Quake3Foundation

extension RenderModels {
    /// The first four bytes of a mesh model file (`MD3_IDENT`).
    static let meshIdentity: [UInt8] = Array("IDP3".utf8)

    /// The first four bytes of a skeletal model file, which 1.32b's renderer read and no retail file uses
    /// (`MD4_IDENT`).
    static let skeletalIdentity: [UInt8] = Array("IDP4".utf8)

    /// The mesh file version id reads (`MD3_VERSION`).
    static let meshVersion: Int32 = 15

    /// Returns the handle of a model, reading its files the first time its name is asked for
    /// (`RE_RegisterModel` and `R_LoadMD3`, `tr_model.c`).
    ///
    /// Levels are read coarsest first, `name_2.md3`, `name_1.md3`, then `name` itself, and each level's surfaces
    /// find their materials in that order, as id's did, so that material handles come out the same. A level
    /// whose file is missing is skipped; one that can't be read ends the search, and the model is bad when that
    /// is the finest. Finer levels that weren't read repeat the next coarser one.
    ///
    /// ```swift
    /// let handle = try models.register(
    ///     "models/weapons2/shotgun/shotgun.md3", loading: { try assets.files.contents(of: $0) },
    ///     materials: &registry, notices: &notices)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The model's path.
    ///   - read: Called with each level's path; returns its bytes, or `nil` when there is no such file.
    ///   - materials: The registry the surfaces' materials are found in.
    ///   - notices: Where id's warnings are added.
    /// - Returns: The handle, or 0 for an empty or long name, a full list, or a model that can't be read.
    /// - Throws: `EngineError.drop` when a material's image is damaged.
    public mutating func register(
        _ name: String, loading read: (String) throws(MalformedDataError) -> [UInt8]?,
        materials: inout MaterialRegistry, notices: inout [ConsoleNotice]
    ) throws(EngineError) -> Int32 {
        guard !name.isEmpty else {
            notices.append(ConsoleNotice("RE_RegisterModel: NULL name\n"))
            return 0
        }
        guard name.gameBytes.count < GamePath.maximumLength else {
            notices.append(ConsoleNotice("Model name exceeds MAX_QPATH\n"))
            return 0
        }
        if let index = models.firstIndex(where: { $0.name == name }) {
            return models[index].kind == .bad ? 0 : Int32(index)
        }
        guard models.count < Self.maximumCount else {
            notices.append(ConsoleNotice("RE_RegisterModel: R_AllocModel() failed for '\(name)'\n"))
            return 0
        }
        // The level number, finest first, of each file read.
        var loaded: [Int: (MD3Model, [[MaterialHandle]])] = [:]
        // R_LoadMD3 adds each level's `ofsEnd` to the model's `dataSize`.
        var dataSize = 0
        for level in stride(from: ModelLevels.maximumCount - 1, through: 0, by: -1) {
            let path = ModelLevels.path(ofLevel: level, of: name)
            let contents: [UInt8]?
            do {
                contents = try read(path)
            } catch {
                contents = nil
            }
            guard let contents else { continue }
            let identity = Array(contents.prefix(4))
            if identity == Self.skeletalIdentity {
                // R_LoadMD4 checks the version first; the port draws no skeletal model, which no retail file is.
                let version = contents.count >= 8 ? Int32(littleEndianBytes: contents[4..<8]) : 0
                let text =
                    version == 1
                    ? "R_LoadMD4: \(name) is a skeletal model, which this renderer does not draw\n"
                    : "R_LoadMD4: \(name) has wrong version (\(version) should be 1)\n"
                notices.append(ConsoleNotice(text))
                if level == 0 { return addBad(name) } else { break }
            }
            guard identity == Self.meshIdentity else {
                notices.append(ConsoleNotice("RE_RegisterModel: unknown fileid for \(name)\n"))
                return addBad(name)
            }
            guard let model = try readLevel(contents, path: path, name: name, notices: &notices) else {
                if level == 0 { return addBad(name) } else { break }
            }
            var handles: [[MaterialHandle]] = []
            for surface in model.surfaces {
                var surfaceHandles: [MaterialHandle] = []
                for materialName in surface.materialNames {
                    let found = try materials.find(materialName, lightmap: .none, mipmapsRawImage: true)
                    surfaceHandles.append(materials[found].isDefault ? materials.defaultMaterial : found)
                }
                handles.append(surfaceHandles)
            }
            loaded[level] = (model, handles)
            dataSize += Self.declaredSize(of: contents)
        }
        guard let coarsest = loaded.keys.max() else { return addBad(name) }
        var levels: [MD3Model] = []
        var handles: [[[MaterialHandle]]] = []
        var sources: [Int] = []
        // Finer levels without a file of their own repeat the next coarser one that has one.
        for level in 0...coarsest {
            guard let source = (level...coarsest).first(where: { loaded[$0] != nil }),
                let (model, surfaces) = loaded[source]
            else { continue }
            levels.append(model)
            handles.append(surfaces)
            sources.append(source)
        }
        meshes.append(
            MeshModel(name: name, levels: levels, materials: handles, sources: sources, dataSize: dataSize))
        models.append((name, .mesh(meshes.count - 1)))
        return Int32(models.count - 1)
    }

    /// Reads one level's file, or returns `nil` with id's warning when it can't be read (`R_LoadMD3`).
    ///
    /// - Parameters:
    ///   - contents: The file's bytes, which start with the mesh identity.
    ///   - path: The level's path, for errors.
    ///   - name: The model's name, for warnings.
    ///   - notices: Where the warning is added.
    /// - Returns: The model, or `nil`.
    /// - Throws: `EngineError.drop` for a surface larger than a batch, as id's `ri.Error` did.
    private func readLevel(_ contents: [UInt8], path: String, name: String, notices: inout [ConsoleNotice])
        throws(EngineError) -> MD3Model?
    {
        let version = contents.count >= 8 ? Int32(littleEndianBytes: contents[4..<8]) : 0
        guard version == Self.meshVersion else {
            notices.append(
                ConsoleNotice(
                    "R_LoadMD3: \(name) has wrong version (\(version) should be \(Self.meshVersion))\n"))
            return nil
        }
        do {
            return try MD3Model(contents: contents, file: path)
        } catch {
            notices.append(ConsoleNotice("R_LoadMD3: \(name): \(error)\n"))
            return nil
        }
    }

    /// Returns the size a mesh file's header gives for the whole file (`ofsEnd`, the header's last field, at byte
    /// 104 of `md3Header_t`), or 0 when the header is cut short.
    ///
    /// - Parameter contents: The file's bytes.
    /// - Returns: The size in bytes.
    static func declaredSize(of contents: [UInt8]) -> Int {
        let offset = 104
        guard contents.count >= offset + 4 else { return 0 }
        return Int(Int32(littleEndianBytes: contents[offset..<(offset + 4)]))
    }

    /// Keeps a name that failed with the bad model's kind, so that it isn't read again, and returns 0.
    ///
    /// - Parameter name: The model's name.
    /// - Returns: 0.
    private mutating func addBad(_ name: String) -> Int32 {
        models.append((name, .bad))
        return 0
    }
}

extension Int32 {
    /// Creates a number from four bytes, least significant first.
    ///
    /// - Parameter bytes: Exactly four bytes.
    fileprivate init(littleEndianBytes bytes: ArraySlice<UInt8>) {
        self = bytes.reversed().reduce(Int32(0)) { $0 << 8 | Int32($1) }
    }
}
