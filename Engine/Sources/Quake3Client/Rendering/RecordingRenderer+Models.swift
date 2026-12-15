// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3Game

extension RecordingRenderer {
    /// Records a model's registration and returns its handle (`registermodel`).
    ///
    /// - Parameter name: The model's path, or `*n` for inline model `n`.
    /// - Returns: The handle, or 0 when the model can't be found.
    public func registerModel(_ name: String) -> Int32 {
        let handle = findModel(name)
        recording.record("registermodel\t\(name)\t\(handle)")
        return handle
    }

    /// Returns a model's handle, registering it when it is new, as `RE_RegisterModel` finds models (`tr_model.c`).
    ///
    /// The levels of detail are tried from the lowest (`_2.md3`) to the file itself. A level that is missing
    /// leaves the answer as the level before it left it; one without the MD3 identifier ends the search, not found.
    ///
    /// - Parameter name: The model's path.
    /// - Returns: The handle, or 0 when the name is empty or too long or the model isn't there.
    private func findModel(_ name: String) -> Int32 {
        let bytes = name.gameBytes
        guard !bytes.isEmpty, bytes.count < GamePath.maximumLength else { return 0 }
        if let index = models.firstIndex(where: { $0.name == name }) {
            return models[index].isFound ? Int32(index + 1) : 0
        }
        var isFound = false
        var levelZero: MD3Model?
        for level in stride(from: 2, through: 0, by: -1) {
            guard let contents = try? files.contents(of: Self.path(ofLevel: level, of: bytes)) else { continue }
            guard contents.starts(with: Array("IDP3".utf8)) else {
                isFound = false
                break
            }
            isFound = true
            if level == 0 { levelZero = try? MD3Model(contents: contents, file: name) }
        }
        models.append(Model(name: name, isFound: isFound, file: levelZero, inlineBounds: nil))
        return isFound ? Int32(models.count) : 0
    }

    /// Returns the path of a model's level of detail: the name itself for level 0, or the name without its
    /// extension (cut at the last dot) followed by `_1.md3` or `_2.md3`.
    ///
    /// ```swift
    /// RecordingRenderer.path(ofLevel: 1, of: Array("models/a.md3".utf8))  // "models/a_1.md3"
    /// ```
    ///
    /// - Parameters:
    ///   - level: The level, 0 to 2.
    ///   - name: The model's name.
    /// - Returns: The path.
    static func path(ofLevel level: Int, of name: [UInt8]) -> String {
        guard level > 0 else { return String(gameBytes: name) }
        let stem = name.lastIndex(of: UInt8(ascii: ".")).map { Array(name[..<$0]) } ?? name
        return String(gameBytes: stem) + "_\(level).md3"
    }

    /// Records a skin's registration and returns its handle (`registerskin`).
    ///
    /// - Parameter name: The skin file's path.
    /// - Returns: The handle, or 0 for a bad name.
    public func registerSkin(_ name: String) -> Int32 {
        let handle = findSkin(name)
        recording.record("registerskin\t\(name)\t\(handle)")
        return handle
    }

    /// Returns a skin's handle, registering it when it is new, as `RE_RegisterSkin` does (`tr_image.c`).
    ///
    /// - Parameter name: The skin's path.
    /// - Returns: The handle, or 0 when the name is empty or too long, or the file is missing or has no surfaces.
    private func findSkin(_ name: String) -> Int32 {
        let bytes = name.gameBytes
        guard !bytes.isEmpty, bytes.count < GamePath.maximumLength else { return 0 }
        if let index = skins.firstIndex(where: { $0.name.matchesIgnoringCase(name) }) {
            return skins[index].isFound ? Int32(index + 1) : 0
        }
        var isFound = true
        if bytes.count >= 5, bytes.suffix(5).elementsEqual(".skin".utf8) {
            let contents = (try? files.contents(of: name)) ?? nil
            isFound = contents.map { !SkinFile(text: $0).surfaces.isEmpty } ?? false
        }
        skins.append((name, isFound))
        return isFound ? Int32(skins.count) : 0
    }

    /// Returns the model of a handle, or `nil` for one the renderer didn't give out.
    ///
    /// - Parameter handle: The handle.
    /// - Returns: The model.
    private func model(_ handle: Int32) -> Model? {
        handle >= 1 && Int(handle) <= models.count ? models[Int(handle) - 1] : nil
    }

    /// Returns a model tag's orientation between two frames, from the model's file (`lerptag`).
    ///
    /// - Parameters:
    ///   - model: The model's handle.
    ///   - startFrame: The frame the blend starts from.
    ///   - endFrame: The frame the blend goes to.
    ///   - fraction: How far between the two, from 0 to 1.
    ///   - name: The tag's name.
    /// - Returns: The orientation, and whether the tag was found.
    public func interpolateTag(
        of model: Int32, from startFrame: Int32, to endFrame: Int32, fraction: Float, named name: String
    ) -> (orientation: TagOrientation, isFound: Bool) {
        var orientation = TagOrientation.none
        var isFound = false
        if let file = self.model(model)?.file, let start = file.tag(named: name, frame: Int(startFrame)),
            let end = file.tag(named: name, frame: Int(endFrame))
        {
            // R_LerpTag (tr_model.c), each product rounded before the sum.
            let backLerp = 1 - fraction
            func blend(_ first: Vector3, _ second: Vector3) -> Vector3 {
                let back = first * backLerp
                let front = second * fraction
                return back + front
            }
            orientation.origin = blend(start.origin, end.origin)
            orientation.axis = Axis(
                forward: blend(start.axis.forward, end.axis.forward).normalized,
                left: blend(start.axis.left, end.axis.left).normalized,
                up: blend(start.axis.up, end.axis.up).normalized)
            isFound = true
        }
        var writer = WordWriter()
        writer.append(raw: orientation.words)
        recording.record(
            "lerptag\t\(model)\t\(startFrame)\t\(endFrame)\t\(fraction.bitPattern.hexadecimalWord)\t\(name)"
                + "\t\(isFound ? 1 : 0)" + writer.hexadecimalFields)
        return (orientation, isFound)
    }

    /// Returns a model's bounds: an inline model's, or the first frame's of a model file (`modelbounds`).
    ///
    /// - Parameter model: The model's handle.
    /// - Returns: The bounds; empty for a model that isn't loaded.
    public func bounds(ofModel model: Int32) -> Bounds {
        let found = self.model(model)
        let bounds =
            found?.inlineBounds ?? found?.file?.frames.first?.bounds ?? Bounds(minimum: .zero, maximum: .zero)
        recording.record(
            "modelbounds\t\(model)" + bounds.minimum.recordedFields + bounds.maximum.recordedFields)
        return bounds
    }
}
