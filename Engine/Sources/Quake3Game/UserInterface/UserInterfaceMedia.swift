// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The handles of the shaders and sounds every menu uses (the `uis` handles of `ui_atoms.c` and the globals of
/// `ui_qmenu.c`).
///
/// ``NativeUserInterface/cacheMenuMedia()`` fills it at start-up and each time a menu opens or a console command
/// runs (`Menu_Cache`), so a renderer that was restarted hands out fresh handles. Sounds are `sfxHandle_t`
/// numbers; 0 means none.
///
/// ```swift
/// services.startLocalSound(media.moveSound, channel: NativeUserInterface.localSoundChannel)
/// ```
struct UserInterfaceMedia {
    /// The 16 by 16 font of fixed-width characters (`uis.charset`, `gfx/2d/bigchars`).
    var characters: Int32 = 0

    /// The proportional font (`uis.charsetProp`, `menu/art/font1_prop.tga`).
    var proportionalFont: Int32 = 0

    /// The glow drawn over pulsing proportional text (`uis.charsetPropGlow`, `menu/art/font1_prop_glo.tga`).
    var proportionalGlow: Int32 = 0

    /// The big banner font (`uis.charsetPropB`, `menu/art/font2_prop.tga`).
    var bannerFont: Int32 = 0

    /// The mouse cursor (`uis.cursor`, `menu/art/3_cursor2`).
    var cursor: Int32 = 0

    /// A radio button that is on (`uis.rb_on`, `menu/art/switch_on`).
    var radioOn: Int32 = 0

    /// A radio button that is off (`uis.rb_off`, `menu/art/switch_off`).
    var radioOff: Int32 = 0

    /// The plain white shader that coloured rectangles use (`uis.whiteShader`, `white`).
    var white: Int32 = 0

    /// The background of full-screen menus, with the logo (`uis.menuBackShader`, `menuback`, or
    /// `menubackRagePro` on a Rage Pro).
    var background: Int32 = 0

    /// The background of full-screen menus without the logo (`uis.menuBackNoLogoShader`, `menubacknologo`).
    var backgroundWithoutLogo: Int32 = 0

    /// The sound of a menu opening (`menu_in_sound`, `sound/misc/menu1.wav`).
    var inSound: Int32 = 0

    /// The sound of the cursor moving or an item changing (`menu_move_sound`, `sound/misc/menu2.wav`).
    var moveSound: Int32 = 0

    /// The sound of a menu closing (`menu_out_sound`, `sound/misc/menu3.wav`).
    var outSound: Int32 = 0

    /// The sound of a key that does nothing (`menu_buzz_sound`, `sound/misc/menu4.wav`).
    var buzzSound: Int32 = 0

    /// The handle a key gives back when it was used but makes no sound (`menu_null_sound`): -1.
    var nullSound: Int32 = 0

    /// The sound of the player model changing weapon (`weaponChangeSound`, `sound/weapons/change.wav`).
    var weaponChangeSound: Int32 = 0

    /// The groove of a slider (`sliderBar`, `menu/art/slider2`).
    var sliderBar: Int32 = 0

    /// A slider's thumb (`sliderButton_0`, `menu/art/sliderbutt_0`).
    var sliderButton: Int32 = 0

    /// A slider's thumb while the slider has the cursor (`sliderButton_1`, `menu/art/sliderbutt_1`).
    var sliderButtonFocused: Int32 = 0
}

extension NativeUserInterface {
    /// The value of `glconfig.hardwareType` for an ATI Rage Pro (`GLHW_RAGEPRO`, `tr_types.h`).
    static let ragePro: Int32 = 3

    /// Loads the media every menu uses and keeps their handles (`Menu_Cache`, `ui_qmenu.c`).
    ///
    /// The order of the registrations is id's, so the renderer and the sound system see the same calls.
    ///
    /// - Throws: `EngineError` when the sound system can't take more.
    mutating func cacheMenuMedia() throws(EngineError) {
        media.characters = services.registerShaderWithoutMipmaps("gfx/2d/bigchars")
        media.proportionalFont = services.registerShaderWithoutMipmaps("menu/art/font1_prop.tga")
        media.proportionalGlow = services.registerShaderWithoutMipmaps("menu/art/font1_prop_glo.tga")
        media.bannerFont = services.registerShaderWithoutMipmaps("menu/art/font2_prop.tga")
        media.cursor = services.registerShaderWithoutMipmaps("menu/art/3_cursor2")
        media.radioOn = services.registerShaderWithoutMipmaps("menu/art/switch_on")
        media.radioOff = services.registerShaderWithoutMipmaps("menu/art/switch_off")
        media.white = services.registerShaderWithoutMipmaps("white")
        media.background = services.registerShaderWithoutMipmaps(
            graphics.hardwareType == Self.ragePro ? "menubackRagePro" : "menuback")
        media.backgroundWithoutLogo = services.registerShaderWithoutMipmaps("menubacknologo")
        media.inSound = try services.registerSound("sound/misc/menu1.wav", isCompressed: false)
        media.moveSound = try services.registerSound("sound/misc/menu2.wav", isCompressed: false)
        media.outSound = try services.registerSound("sound/misc/menu3.wav", isCompressed: false)
        media.buzzSound = try services.registerSound("sound/misc/menu4.wav", isCompressed: false)
        media.weaponChangeSound = try services.registerSound("sound/weapons/change.wav", isCompressed: false)
        media.nullSound = -1
        media.sliderBar = services.registerShaderWithoutMipmaps("menu/art/slider2")
        media.sliderButton = services.registerShaderWithoutMipmaps("menu/art/sliderbutt_0")
        media.sliderButtonFocused = services.registerShaderWithoutMipmaps("menu/art/sliderbutt_1")
    }
}
