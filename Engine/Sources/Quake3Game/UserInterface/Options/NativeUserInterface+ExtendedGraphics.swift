// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// The variable that shows the port's own system pages in place of id's: 1 for the port's, as the app's host
    /// starts it, 0 or unset for id's (D-24).
    static let extendedOptionsVariable = "ui_extendedOptions"

    /// A Boolean value that indicates whether the system pages and game options show the port's settings (D-24).
    ///
    /// The engine leaves `ui_extendedOptions` unset, so the comparisons with `ui.qvm` (T13.8) see id's pages.
    var showsExtendedOptions: Bool { services.variableValue(Self.extendedOptionsVariable) != 0 }

    /// The port's graphics page's spin controls, in their order down the page: label, choices and slot.
    static let extendedGraphicsSpinControls: [(String, [String], ExtendedGraphicsSlot)] = [
        ("Fullscreen:", ["Off", "On"], .fullscreen), ("V-Sync:", ["Off", "On"], .verticalSync),
        ("Max FPS:", GraphicsChoices.frameRateNames, .maximumFrameRate),
        ("Lighting:", ["Lightmap", "Vertex"], .lighting),
        ("Geometric Detail:", ["Low", "Medium", "High"], .geometry),
    ]

    /// The port's graphics page's spin controls below the texture detail slider.
    static let extendedGraphicsLowerSpinControls: [(String, [String], ExtendedGraphicsSlot)] = [
        ("Texture Filter:", ["Bilinear", "Trilinear"], .filter),
        ("Anisotropic Filter:", GraphicsChoices.anisotropyNames, .anisotropy),
        ("Anti-Aliasing:", GraphicsChoices.antialiasingNames, .antialiasing),
        ("Fog:", GraphicsChoices.fogNames, .fog), ("Fog Lights:", (0...8).map(String.init), .fogLights),
        ("Haze:", GraphicsChoices.hazeNames, .haze), ("Shadows:", GraphicsChoices.shadowNames, .shadows),
    ]

    /// Opens the port's graphics page with the cursor on its tab (D-24), laid out as id's graphics page is
    /// (`GraphicsOptions_MenuInit`, `ui_video.c`): the preset, then one row of 18 for each setting.
    ///
    /// ```swift
    /// if showsExtendedOptions { try extendedGraphicsOptionsMenu() }
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func extendedGraphicsOptionsMenu() throws(EngineError) {
        registerPictures(MenuArt.graphicsOptions)
        let menu = MenuIdentifier.extendedGraphicsOptions
        menus[menu] = MenuFramework(draw: .extendedGraphicsOptions, wrapsAround: true, isFullscreen: true)
        var items = titleAndFrames("SYSTEM SETUP")
        items += systemTabs(current: .graphics, firstIdentifier: 106, callback: .extendedGraphicsOptions)
        let row = Self.bigSize + 2
        var y = 240 - 7 * row
        var preset = optionItem(.spinControl, "Graphics Settings:", 0, x: 400, y: y, menu: .extendedGraphicsOptions)
        preset.list.names = GraphicsChoices.presetNames
        items.append(preset)
        y += 2 * row
        for (name, names, _) in Self.extendedGraphicsSpinControls {
            var item = optionItem(.spinControl, name, 0, x: 400, y: y, menu: .extendedGraphicsOptions)
            item.list.names = names
            items.append(item)
            y += row
        }
        var detail = optionItem(.slider, "Texture Detail:", 0, x: 400, y: y, menu: .extendedGraphicsOptions)
        detail.slider = MenuSlider(minimum: 0, maximum: 3)
        items.append(detail)
        y += row
        for (name, names, _) in Self.extendedGraphicsLowerSpinControls {
            var item = optionItem(.spinControl, name, 0, x: 400, y: y, menu: .extendedGraphicsOptions)
            item.list.names = names
            items.append(item)
            y += row
        }
        items.append(
            button(
                "menu/art/back_0", focus: "menu/art/back_1", identifier: 0, callback: .extendedGraphicsOptions,
                onRight: false))
        var apply = button(
            "menu/art/accept_0", focus: "menu/art/accept_1", identifier: 0, callback: .applyExtendedGraphics,
            onRight: true)
        apply.flags.formUnion([.hidden, .inactive])
        items.append(apply)
        for item in items { try addItem(item, to: menu) }
        currentGraphics = readGraphicsChoices()
        setGraphicsSwitches()
        initialGraphics = currentGraphics
        try pushSystemPage(menu, tab: .graphics)
    }

    /// The value of a widget of the port's graphics page.
    ///
    /// - Parameter slot: The widget.
    /// - Returns: Its value, or 0 if the page isn't built.
    func extendedGraphicsValue(_ slot: ExtendedGraphicsSlot) -> Int32 {
        item(.extendedGraphicsOptions, slot.rawValue)?.value ?? 0
    }

    /// Sets the value of a widget of the port's graphics page.
    ///
    /// - Parameters:
    ///   - slot: The widget.
    ///   - value: Its new value.
    mutating func setExtendedGraphicsValue(_ slot: ExtendedGraphicsSlot, _ value: Int32) {
        menus[.extendedGraphicsOptions]?.items[slot.rawValue].value = value
    }

    /// The choices the port's graphics page shows; setting them moves its widgets, the texture detail slider
    /// included.
    var currentGraphics: GraphicsChoices {
        get {
            let detail = item(.extendedGraphicsOptions, ExtendedGraphicsSlot.textureDetail.rawValue)?.slider.value
            return GraphicsChoices(
                fullscreen: extendedGraphicsValue(.fullscreen), textureDetail: Int32(truncating: detail ?? 0),
                lighting: extendedGraphicsValue(.lighting), geometry: extendedGraphicsValue(.geometry),
                filter: extendedGraphicsValue(.filter), anisotropy: extendedGraphicsValue(.anisotropy),
                antialiasing: extendedGraphicsValue(.antialiasing), fog: extendedGraphicsValue(.fog),
                fogLights: extendedGraphicsValue(.fogLights), haze: extendedGraphicsValue(.haze),
                shadows: extendedGraphicsValue(.shadows))
        }
        set {
            setExtendedGraphicsValue(.fullscreen, newValue.fullscreen)
            menus[.extendedGraphicsOptions]?.items[ExtendedGraphicsSlot.textureDetail.rawValue].slider.value =
                Float(newValue.textureDetail)
            setExtendedGraphicsValue(.lighting, newValue.lighting)
            setExtendedGraphicsValue(.geometry, newValue.geometry)
            setExtendedGraphicsValue(.filter, newValue.filter)
            setExtendedGraphicsValue(.anisotropy, newValue.anisotropy)
            setExtendedGraphicsValue(.antialiasing, newValue.antialiasing)
            setExtendedGraphicsValue(.fog, newValue.fog)
            setExtendedGraphicsValue(.fogLights, newValue.fogLights)
            setExtendedGraphicsValue(.haze, newValue.haze)
            setExtendedGraphicsValue(.shadows, newValue.shadows)
        }
    }

    /// Returns the choices the renderer's and cgame's variables hold now, each fitted to the nearest choice the
    /// page offers.
    ///
    /// - Returns: The choices.
    func readGraphicsChoices() -> GraphicsChoices {
        func number(_ name: String) -> Float { services.variableValue(name) }
        func whole(_ name: String) -> Int32 { Int32(truncating: number(name)) }
        var choices = GraphicsChoices()
        choices.fullscreen = whole("r_fullscreen") != 0 ? 1 : 0
        choices.textureDetail = Int32(truncating: min(max(3 - number("r_picmip"), 0), 3))
        choices.lighting = whole("r_vertexLight") != 0 ? 1 : 0
        // ui_video.c: GraphicsOptions_SetMenuItems reads the geometry this way.
        if number("r_lodBias") > 0 {
            choices.geometry = number("r_subdivisions") >= 20 ? 0 : 1
        } else {
            choices.geometry = 2
        }
        let isNearest = services.variableText("r_textureMode").matchesIgnoringCase("GL_LINEAR_MIPMAP_NEAREST")
        choices.filter = isNearest ? 0 : 1
        let anisotropy = number("r_ext_max_anisotropy")
        let level = GraphicsChoices.anisotropyLevels.lastIndex { $0 <= anisotropy } ?? 0
        choices.anisotropy = whole("r_ext_texture_filter_anisotropic") != 0 ? Int32(level) + 1 : 0
        let samples = number("r_ext_multisample")
        choices.antialiasing = Int32(GraphicsChoices.sampleCounts.lastIndex { $0 <= samples } ?? 0)
        choices.fog = min(max(whole("r_fog"), 0), 2)
        choices.fogLights = min(max(whole("r_fogShadowLights"), 0), 8)
        let haze = number("r_fogHaze")
        choices.haze = haze <= 0 ? 0 : haze >= 4096 ? 1 : 2
        choices.shadows = min(max(whole("cg_shadows"), 0), 5)
        return choices
    }

    /// Sets V-Sync and Max FPS from `r_swapInterval` and `com_maxfps`; a cap the page doesn't offer shows as the
    /// nearest that it does.
    private mutating func setGraphicsSwitches() {
        setExtendedGraphicsValue(.verticalSync, services.variableValue("r_swapInterval") != 0 ? 1 : 0)
        let cap = services.variableValue("com_maxfps")
        let nearest = GraphicsChoices.frameRates.indices.min { first, second in
            abs(GraphicsChoices.frameRates[first] - cap) < abs(GraphicsChoices.frameRates[second] - cap)
        }
        setExtendedGraphicsValue(.maximumFrameRate, Int32(nearest ?? 0))
    }
}
