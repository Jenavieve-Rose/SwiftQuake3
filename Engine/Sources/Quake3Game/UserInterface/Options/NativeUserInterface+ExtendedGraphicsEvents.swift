// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// Answers a widget of the port's graphics page (D-24), as `GraphicsOptions_Event` and
    /// `GraphicsOptions_TQEvent` (`ui_video.c`) answer id's.
    ///
    /// A tab opens its page and back closes this one; a preset sets the picture choices it names; the texture
    /// detail slider rounds to the nearest step; V-Sync and Max FPS are set at once, since they need no restart.
    /// The other widgets wait for the accept button.
    ///
    /// - Parameters:
    ///   - index: The widget's place.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when a variable can't be set or a menu opened or closed.
    mutating func extendedGraphicsEvent(_ index: Int, event: MenuEvent) throws(EngineError) {
        guard event == .activated, let target = item(.extendedGraphicsOptions, index) else { return }
        if let tab = SystemTab(rawValue: target.identifier - 106) {
            try openSystemTab(tab, from: .graphics)
            return
        }
        switch ExtendedGraphicsSlot(rawValue: index) {
        case .preset:
            let preset = Int(target.value)
            guard GraphicsChoices.presets.indices.contains(preset) else { return }
            currentGraphics = currentGraphics.applying(GraphicsChoices.presets[preset])
        case .textureDetail:
            let detail = Int32(truncating: target.slider.value + 0.5)
            menus[.extendedGraphicsOptions]?.items[index].slider.value = Float(detail)
        case .verticalSync:
            try services.setVariableValue("r_swapInterval", to: Float(target.value))
        case .maximumFrameRate:
            let choice = Int(target.value)
            guard GraphicsChoices.frameRates.indices.contains(choice) else { return }
            try services.setVariableValue("com_maxfps", to: GraphicsChoices.frameRates[choice])
        case .back: try popMenu()
        default: break
        }
    }

    /// Draws the port's graphics page after fixing up its widgets, as `GraphicsOptions_MenuDraw` does.
    ///
    /// - Throws: `EngineError` when an item's drawing stops the level.
    mutating func drawExtendedGraphicsOptions() throws(EngineError) {
        updateExtendedGraphicsItems()
        try drawItems(of: .extendedGraphicsOptions)
    }

    /// Greys the fog lights and haze unless the fog is volumetric, shows the accept button once a choice differs
    /// from the opening ones, and names the preset the choices match, as `GraphicsOptions_UpdateMenuItems` and
    /// `GraphicsOptions_CheckConfig` do for id's page.
    private mutating func updateExtendedGraphicsItems() {
        let current = currentGraphics
        for slot in [ExtendedGraphicsSlot.fogLights, .haze] {
            if current.fog == 2 {
                menus[.extendedGraphicsOptions]?.items[slot.rawValue].flags.remove(.grayed)
            } else {
                menus[.extendedGraphicsOptions]?.items[slot.rawValue].flags.insert(.grayed)
            }
        }
        let apply = ExtendedGraphicsSlot.apply.rawValue
        if current != initialGraphics {
            menus[.extendedGraphicsOptions]?.items[apply].flags.subtract([.hidden, .inactive])
        } else {
            menus[.extendedGraphicsOptions]?.items[apply].flags.formUnion([.hidden, .inactive])
        }
        let match = GraphicsChoices.presets.firstIndex { current.matches($0) }
        setExtendedGraphicsValue(.preset, Int32(match ?? GraphicsChoices.presets.count))
    }

    /// Stores the port's graphics choices in the renderer's and cgame's variables and restarts the renderer, as
    /// `GraphicsOptions_ApplyChanges` (`ui_video.c`) does for id's page.
    ///
    /// The fog, the anti-aliasing, the anisotropic filtering and the shadow maps are all made when the renderer
    /// starts or a map loads, so every choice waits for `vid_restart`.
    ///
    /// - Parameter event: What happened to the accept button; only choosing it does anything.
    /// - Throws: `EngineError` when a variable can't be set.
    mutating func applyExtendedGraphics(_ event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        let choices = currentGraphics
        try services.setVariableValue("r_fullscreen", to: Float(choices.fullscreen))
        try services.setVariableValue("r_picmip", to: Float(3 - choices.textureDetail))
        try services.setVariableValue("r_vertexLight", to: Float(choices.lighting))
        // ui_video.c: GraphicsOptions_ApplyChanges stores the geometry this way.
        let geometry: (lodBias: Float, subdivisions: Float) =
            switch choices.geometry {
            case 2: (0, 4)
            case 1: (1, 12)
            default: (1, 20)
            }
        try services.setVariableValue("r_lodBias", to: geometry.lodBias)
        try services.setVariableValue("r_subdivisions", to: geometry.subdivisions)
        let mode = choices.filter != 0 ? "GL_LINEAR_MIPMAP_LINEAR" : "GL_LINEAR_MIPMAP_NEAREST"
        try services.setVariable("r_textureMode", to: mode)
        let level = Int(choices.anisotropy) - 1
        try services.setVariableValue("r_ext_texture_filter_anisotropic", to: level >= 0 ? 1 : 0)
        if GraphicsChoices.anisotropyLevels.indices.contains(level) {
            try services.setVariableValue("r_ext_max_anisotropy", to: GraphicsChoices.anisotropyLevels[level])
        }
        let samples = Int(choices.antialiasing)
        if GraphicsChoices.sampleCounts.indices.contains(samples) {
            try services.setVariableValue("r_ext_multisample", to: GraphicsChoices.sampleCounts[samples])
        }
        try services.setVariableValue("r_fog", to: Float(choices.fog))
        try services.setVariableValue("r_fogShadowLights", to: Float(choices.fogLights))
        let haze = Int(choices.haze)
        if GraphicsChoices.hazeDistances.indices.contains(haze) {
            try services.setVariableValue("r_fogHaze", to: GraphicsChoices.hazeDistances[haze])
        }
        try services.setVariableValue("cg_shadows", to: Float(choices.shadows))
        try services.executeText("vid_restart\n", timing: .append)
    }
}
