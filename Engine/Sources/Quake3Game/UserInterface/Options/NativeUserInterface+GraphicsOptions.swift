// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// The value of `glconfig.driverType` for a 3Dfx standalone driver (`GLDRV_VOODOO`, `tr_types.h`).
    static let voodooDriver: Int32 = 2

    /// The drivers `r_glDriver` names: the retail bytecode was built with the Linux names (`s_drivers`,
    /// `ui_video.c`).
    static let driverLibraries = ["libGL.so.1", "libMesaVoodooGL.so"]

    /// The graphics page's spin controls after its preset: label, names and slot.
    static let graphicsSpinControls: [(String, [String], GraphicsSlot)] = [
        ("GL Driver:", ["Default", "Voodoo"], .driver), ("GL Extensions:", ["Off", "On"], .extensions),
        (
            "Video Mode:",
            [
                "320x240", "400x300", "512x384", "640x480", "800x600", "960x720", "1024x768", "1152x864", "1280x1024",
                "1600x1200", "2048x1536", "856x480 wide screen",
            ], .mode
        ),
        ("Color Depth:", ["Default", "16 bit", "32 bit"], .colourDepth), ("Fullscreen:", ["Off", "On"], .fullscreen),
        ("Lighting:", ["Lightmap", "Vertex"], .lighting), ("Geometric Detail:", ["Low", "Medium", "High"], .geometry),
    ]

    /// Opens the graphics options with the cursor on their tab (`UI_GraphicsOptionsMenu` and
    /// `GraphicsOptions_MenuInit`, `ui_video.c`).
    ///
    /// When `ui_extendedOptions` is 1 the port's own graphics page opens instead (D-24).
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func graphicsOptionsMenu() throws(EngineError) {
        if showsExtendedOptions {
            try extendedGraphicsOptionsMenu()
            return
        }
        registerPictures(MenuArt.graphicsOptions)
        menus[.graphicsOptions] = MenuFramework(draw: .graphicsOptions, wrapsAround: true, isFullscreen: true)
        var items = titleAndFrames("SYSTEM SETUP")
        items += systemTabs(current: .graphics, firstIdentifier: 106, callback: .graphicsOptions)
        var y = 240 - 6 * (Self.bigSize + 2)
        var preset = optionItem(
            .spinControl, "Graphics Settings:", GraphicsItem.preset.rawValue, x: 400, y: y, menu: .graphicsOptions)
        preset.list.names = ["High Quality", "Normal", "Fast", "Fastest", "Custom"]
        items.append(preset)
        y += 2 * (Self.bigSize + 2)
        for (name, names, slot) in Self.graphicsSpinControls {
            var item = MenuItem(type: .spinControl, name: name, x: 400, y: y)
            item.flags = [.pulseIfFocus, .smallFont]
            item.list.names = names
            if slot == .driver { item.value = graphics.driverType == Self.voodooDriver ? 1 : 0 }
            if slot == .mode {
                item.callback = .graphicsOptions
                item.identifier = GraphicsItem.mode.rawValue
            }
            items.append(item)
            y += Self.bigSize + 2
        }
        var detail = MenuItem(type: .slider, name: "Texture Detail:", x: 400, y: y)
        detail.flags = [.pulseIfFocus, .smallFont]
        detail.slider = MenuSlider(minimum: 0, maximum: 3)
        detail.callback = .textureDetail
        items.append(detail)
        y += Self.bigSize + 2
        for (name, names) in [
            ("Texture Quality:", ["Default", "16 bit", "32 bit"]), ("Texture Filter:", ["Bilinear", "Trilinear"]),
        ] {
            var item = MenuItem(type: .spinControl, name: name, x: 400, y: y)
            item.flags = [.pulseIfFocus, .smallFont]
            item.list.names = names
            items.append(item)
            y += Self.bigSize + 2
        }
        y += Self.bigSize - 2
        var information = MenuItem(type: .proportionalText, x: 320, y: y)
        information.flags = [.centreJustify, .pulseIfFocus]
        information.identifier = GraphicsItem.driverInformation.rawValue
        information.callback = .graphicsOptions
        information.text = MenuText(string: "Driver Info", style: [.centre, .smallFont], colour: Self.colourRed)
        items.append(information)
        items.append(
            button(
                "menu/art/back_0", focus: "menu/art/back_1", identifier: GraphicsItem.back.rawValue,
                callback: .graphicsOptions, onRight: false))
        var apply = button(
            "menu/art/accept_0", focus: "menu/art/accept_1", identifier: 0, callback: .applyGraphics, onRight: true)
        apply.flags.formUnion([.hidden, .inactive])
        items.append(apply)
        for item in items { try addItem(item, to: .graphicsOptions) }
        setGraphicsItems()
        initialVideo = currentVideoOptions
        if graphics.driverType == 0 && graphics.hardwareType == 1 {
            menus[.graphicsOptions]?.items[GraphicsSlot.driver.rawValue].flags.formUnion([.hidden, .inactive])
        }
        try pushSystemPage(.graphicsOptions, tab: .graphics)
    }

    /// A graphics widget's value.
    ///
    /// - Parameter slot: The widget.
    /// - Returns: Its value, or 0 if the page isn't built.
    func graphicsValue(_ slot: GraphicsSlot) -> Int32 {
        item(.graphicsOptions, slot.rawValue)?.value ?? 0
    }

    /// Sets a graphics widget's value.
    ///
    /// - Parameters:
    ///   - slot: The widget.
    ///   - value: Its new value.
    mutating func setGraphicsValue(_ slot: GraphicsSlot, _ value: Int32) {
        menus[.graphicsOptions]?.items[slot.rawValue].value = value
    }

    /// The texture detail slider's value.
    var textureDetail: Float {
        get { item(.graphicsOptions, GraphicsSlot.textureDetail.rawValue)?.slider.value ?? 0 }
        set { menus[.graphicsOptions]?.items[GraphicsSlot.textureDetail.rawValue].slider.value = newValue }
    }

    /// The page's choices as they stand, the texture detail cut to a whole number (`GraphicsOptions_GetInitialVideo`).
    var currentVideoOptions: VideoOptions {
        VideoOptions(
            mode: graphicsValue(.mode), fullscreen: graphicsValue(.fullscreen),
            textureDetail: Int32(truncating: textureDetail), lighting: graphicsValue(.lighting),
            colourDepth: graphicsValue(.colourDepth), textureBits: graphicsValue(.textureBits),
            geometry: graphicsValue(.geometry), filter: graphicsValue(.filter), driver: graphicsValue(.driver),
            extensions: graphicsValue(.extensions))
    }

    /// Sets the graphics widgets from the renderer's variables (`GraphicsOptions_SetMenuItems`, `ui_video.c`).
    private mutating func setGraphicsItems() {
        func whole(_ name: String) -> Int32 { Int32(truncating: services.variableValue(name)) }
        let mode = whole("r_mode")
        setGraphicsValue(.mode, mode < 0 ? 3 : mode)
        setGraphicsValue(.fullscreen, whole("r_fullscreen"))
        setGraphicsValue(.extensions, whole("r_allowExtensions"))
        textureDetail = min(max(3 - services.variableValue("r_picmip"), 0), 3)
        setGraphicsValue(.lighting, services.variableValue("r_vertexLight") != 0 ? 1 : 0)
        setGraphicsValue(.textureBits, [16: 1, 32: 2][whole("r_texturebits")] ?? 0)
        let isNearest = services.variableText("r_textureMode").matchesIgnoringCase("GL_LINEAR_MIPMAP_NEAREST")
        setGraphicsValue(.filter, isNearest ? 0 : 1)
        if services.variableValue("r_lodBias") > 0 {
            setGraphicsValue(.geometry, services.variableValue("r_subdivisions") >= 20 ? 0 : 1)
        } else {
            setGraphicsValue(.geometry, 2)
        }
        setGraphicsValue(.colourDepth, [16: 1, 32: 2][whole("r_colorbits")] ?? 0)
        if graphicsValue(.fullscreen) == 0 { setGraphicsValue(.colourDepth, 0) }
        if graphicsValue(.driver) == 1 { setGraphicsValue(.colourDepth, 1) }
    }
}
