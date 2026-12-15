// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A thing to draw in a scene: a model, a sprite, a beam or a lightning bolt (`refEntity_t`, `tr_types.h`).
///
/// The cgame fills one for every entity it shows and hands it to ``SceneRenderer/addEntity(_:)``. Its fields are
/// those of id's structure, in its order; ``init(words:)`` reads one from the 140 bytes a module keeps, and
/// ``words`` gives them back, bit for bit.
///
/// ```swift
/// var entity = RenderEntity()
/// entity.model = rocketModel
/// entity.origin = position
/// renderer.addEntity(entity)
/// ```
public struct RenderEntity: Equatable, Sendable {
    /// The size of the structure in a module's memory, in bytes.
    public static let size = 140

    /// What kind of thing it is: 0 a model, 1 a polygon, 2 a sprite, 3 a beam, 4 a rail core, 5 rail rings,
    /// 6 lightning, 7 a portal surface (`refEntityType_t`).
    public var type: Int32 = 0

    /// The `RF_` flags that change how it is drawn (`renderfx`).
    public var effects: Int32 = 0

    /// The model's handle, or 0.
    public var model: Int32 = 0

    /// Where its light is taken from, when `RF_LIGHTING_ORIGIN` is set.
    public var lightingOrigin = Vector3.zero

    /// The height of the plane its shadow falls on, when `RF_SHADOW_PLANE` is set.
    public var shadowPlane: Float = 0

    /// Its orientation; a scaled one when ``hasUnnormalisedAxes`` is set.
    public var axis = Axis(forward: .zero, left: .zero, up: .zero)

    /// Whether the axis is scaled: nonzero when it is (`nonNormalizedAxes`).
    public var hasUnnormalisedAxes: Int32 = 0

    /// Where it is, or a beam's start.
    public var origin = Vector3.zero

    /// The model's frame.
    public var frame: Int32 = 0

    /// Where it was in the last frame, or a beam's end.
    public var oldOrigin = Vector3.zero

    /// The frame it blends from.
    public var oldFrame: Int32 = 0

    /// How much of ``oldFrame`` to blend in, from 0 (none) to 1.
    public var backLerp: Float = 0

    /// The skin's number inside the model.
    public var skinNumber: Int32 = 0

    /// A skin's handle that replaces the model's, or 0.
    public var customSkin: Int32 = 0

    /// A shader's handle that replaces every surface's, or 0.
    public var customShader: Int32 = 0

    /// The red, green, blue and alpha that shaders asking for the entity's colour use.
    public var shaderColour = SIMD4<UInt8>(repeating: 0)

    /// The texture coordinates that shaders asking for the entity's use.
    public var shaderTextureCoordinates = SIMD2<Float>(repeating: 0)

    /// The time, in seconds, that shaders asking for the entity's use.
    public var shaderTime: Float = 0

    /// A sprite's radius.
    public var radius: Float = 0

    /// A sprite's rotation, in degrees.
    public var rotation: Float = 0

    /// Creates an entity with every field zero.
    public init() {}

    /// Creates an entity from the bytes of id's structure.
    ///
    /// - Parameter bytes: The structure's 140 bytes.
    public init(words bytes: [UInt8]) {
        var reader = MemoryWords(bytes)
        type = reader.integer()
        effects = reader.integer()
        model = reader.integer()
        lightingOrigin = reader.vector()
        shadowPlane = reader.float()
        axis = reader.axis()
        hasUnnormalisedAxes = reader.integer()
        origin = reader.vector()
        frame = reader.integer()
        oldOrigin = reader.vector()
        oldFrame = reader.integer()
        backLerp = reader.float()
        skinNumber = reader.integer()
        customSkin = reader.integer()
        customShader = reader.integer()
        let colour = reader.word()
        shaderColour = SIMD4(
            UInt8(colour & 0xff), UInt8(colour >> 8 & 0xff), UInt8(colour >> 16 & 0xff), UInt8(colour >> 24))
        shaderTextureCoordinates = SIMD2(reader.float(), reader.float())
        shaderTime = reader.float()
        radius = reader.float()
        rotation = reader.float()
    }

    /// The bytes of id's structure.
    public var words: [UInt8] {
        var writer = WordWriter()
        writer.append(type)
        writer.append(effects)
        writer.append(model)
        writer.append(lightingOrigin)
        writer.append(shadowPlane)
        writer.append(axis)
        writer.append(hasUnnormalisedAxes)
        writer.append(origin)
        writer.append(frame)
        writer.append(oldOrigin)
        writer.append(oldFrame)
        writer.append(backLerp)
        writer.append(skinNumber)
        writer.append(customSkin)
        writer.append(customShader)
        writer.append(raw: [shaderColour.x, shaderColour.y, shaderColour.z, shaderColour.w])
        writer.append(shaderTextureCoordinates.x)
        writer.append(shaderTextureCoordinates.y)
        writer.append(shaderTime)
        writer.append(radius)
        writer.append(rotation)
        return writer.bytes
    }
}

/// What a scene is seen from and how (`refdef_t`, `tr_types.h`).
///
/// The cgame fills one each frame and hands it to ``SceneRenderer/renderScene(_:)``. Its fields are those of id's
/// structure, in its order; ``init(words:)`` reads one from the 368 bytes a module keeps, and ``words`` gives them
/// back.
///
/// ```swift
/// let view = RenderView(words: try memory.readBytes(at: address, count: RenderView.size))
/// renderer.renderScene(view)
/// ```
public struct RenderView: Equatable, Sendable {
    /// The size of the structure in a module's memory, in bytes.
    public static let size = 368

    /// The left of the view on the screen, in pixels.
    public var x: Int32 = 0

    /// The top of the view on the screen, in pixels.
    public var y: Int32 = 0

    /// The width of the view, in pixels.
    public var width: Int32 = 0

    /// The height of the view, in pixels.
    public var height: Int32 = 0

    /// The horizontal field of view, in degrees.
    public var horizontalFieldOfView: Float = 0

    /// The vertical field of view, in degrees.
    public var verticalFieldOfView: Float = 0

    /// Where the eye is.
    public var origin = Vector3.zero

    /// Which way the eye looks.
    public var axis = Axis(forward: .zero, left: .zero, up: .zero)

    /// The time in milliseconds that shaders animate by.
    public var time: Int32 = 0

    /// The `RDF_` flags of the view.
    public var flags: Int32 = 0

    /// The bits of the areas that can be seen, one a bit (`areamask`, 32 bytes).
    public var areaMask = [UInt8](repeating: 0, count: 32)

    /// Eight texts of 32 bytes each for shaders that draw text (`text`), as the module left them.
    public var text = [UInt8](repeating: 0, count: 256)

    /// Creates a view with every field zero.
    public init() {}

    /// Creates a view from the bytes of id's structure.
    ///
    /// - Parameter bytes: The structure's 368 bytes.
    public init(words bytes: [UInt8]) {
        var reader = MemoryWords(bytes)
        x = reader.integer()
        y = reader.integer()
        width = reader.integer()
        height = reader.integer()
        horizontalFieldOfView = reader.float()
        verticalFieldOfView = reader.float()
        origin = reader.vector()
        axis = reader.axis()
        time = reader.integer()
        flags = reader.integer()
        areaMask = reader.bytes(32)
        text = reader.bytes(256)
    }

    /// The bytes of id's structure.
    public var words: [UInt8] {
        var writer = WordWriter()
        writer.append(x)
        writer.append(y)
        writer.append(width)
        writer.append(height)
        writer.append(horizontalFieldOfView)
        writer.append(verticalFieldOfView)
        writer.append(origin)
        writer.append(axis)
        writer.append(time)
        writer.append(flags)
        writer.append(raw: areaMask)
        writer.append(raw: text)
        return writer.bytes
    }
}
