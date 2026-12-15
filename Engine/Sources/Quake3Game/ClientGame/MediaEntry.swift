// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// One shader, model or sound the cgame registers at start-up, and the field of ``ClientGameMedia`` that keeps its
/// handle (one line of `CG_RegisterGraphics` or `CG_RegisterSounds`, `cg_main.c`).
///
/// id registers its media with a long run of assignments. The port lists them in tables of entries, in id's order,
/// which ``NativeClientGame/register(_:)`` registers one by one. The renderer and the sound system see the same calls
/// in the same order, and the function that registers them keeps a small stack frame: a debug build gives each of
/// a hundred written-out assignments its own temporaries, about 340 KB in all, more than a secondary thread's stack.
///
/// ```swift
/// try register([
///     .shader(\.viewBloodShader, "viewBloodBlend"),
///     .model(\.armourModel, "models/powerups/armor/armor_yel.md3"),
///     .sound(\.talkSound, "sound/player/talk.wav"),
/// ])
/// ```
enum MediaEntry: Sendable {
    /// A shader or image, kept in a field of ``MediaShaders``; the Boolean says whether its image is mipmapped
    /// (`trap_R_RegisterShader`) or not (`trap_R_RegisterShaderNoMip`).
    case shader(any WritableKeyPath<MediaShaders, Int32> & Sendable, String, hasMipmaps: Bool = true)

    /// A model, kept in a field of ``MediaModels`` (`trap_R_RegisterModel`).
    case model(any WritableKeyPath<MediaModels, Int32> & Sendable, String)

    /// A sound, kept in a field of ``MediaSounds``; the Boolean says whether it may stay compressed
    /// (`trap_S_RegisterSound`).
    case sound(any WritableKeyPath<MediaSounds, Int32> & Sendable, String, isCompressed: Bool = false)
}

extension NativeClientGame {
    /// Registers each entry of a table, in order, and keeps its handle in ``ClientGameLevel/media``.
    ///
    /// - Parameter entries: The shaders, models and sounds, in the order id registers them.
    /// - Throws: `EngineError` when a sound's name is empty.
    mutating func register(_ entries: [MediaEntry]) throws(EngineError) {
        for entry in entries {
            switch entry {
            case .shader(let field, let name, let hasMipmaps):
                level.media.shaders[keyPath: field] = shader(name, hasMipmaps: hasMipmaps)
            case .model(let field, let name): level.media.models[keyPath: field] = model(name)
            case .sound(let field, let name, let isCompressed):
                level.media.sounds[keyPath: field] = try sound(name, isCompressed: isCompressed)
            }
        }
    }
}
