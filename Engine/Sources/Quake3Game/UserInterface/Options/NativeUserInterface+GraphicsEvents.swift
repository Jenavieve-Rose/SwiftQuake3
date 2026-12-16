// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// Answers a graphics item: a tab, the preset, the video mode, the driver information or back
    /// (`GraphicsOptions_Event`, `ui_video.c`).
    ///
    /// - Parameters:
    ///   - index: The item's place.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when a menu can't be opened or closed.
    mutating func graphicsOptionsEvent(_ index: Int, event: MenuEvent) throws(EngineError) {
        guard event == .activated, let target = item(.graphicsOptions, index) else { return }
        if let tab = SystemTab(rawValue: target.identifier - 106) {
            try openSystemTab(tab, from: .graphics)
            return
        }
        switch GraphicsItem(rawValue: target.identifier) {
        case .mode:
            // Voodoo cards only run modes 2 to 6.
            if graphicsValue(.driver) == 1 { setGraphicsValue(.mode, min(max(graphicsValue(.mode), 2), 6)) }
        case .preset:
            let preset = graphicsValue(.preset)
            guard VideoOptions.presets.indices.contains(Int(preset)) else { return }
            let options = VideoOptions.presets[Int(preset)]
            setGraphicsValue(.mode, options.mode)
            textureDetail = Float(options.textureDetail)
            setGraphicsValue(.lighting, options.lighting)
            setGraphicsValue(.colourDepth, options.colourDepth)
            setGraphicsValue(.textureBits, options.textureBits)
            setGraphicsValue(.geometry, options.geometry)
            setGraphicsValue(.filter, options.filter)
            setGraphicsValue(.fullscreen, options.fullscreen)
        case .driverInformation: try driverInformationMenu()
        case .back: try popMenu()
        case .fullscreen, nil: break
        }
    }

    /// Rounds the texture detail to the nearest step once it has moved (`GraphicsOptions_TQEvent`).
    ///
    /// - Parameter event: What happened to the slider; only choosing it does anything.
    mutating func textureDetailEvent(_ event: MenuEvent) {
        guard event == .activated else { return }
        textureDetail = Float(Int32(truncating: textureDetail + 0.5))
    }

    /// Draws the graphics page after fixing up its widgets (`GraphicsOptions_MenuDraw`).
    ///
    /// - Throws: `EngineError` when an item's drawing stops the level.
    mutating func drawGraphicsOptions() throws(EngineError) {
        updateGraphicsItems()
        try drawItems(of: .graphicsOptions)
    }

    /// Greys out what the driver and fullscreen rule out, shows the accept button once a choice differs from
    /// the opening ones, and names the preset the choices match (`GraphicsOptions_UpdateMenuItems` and
    /// `GraphicsOptions_CheckConfig`).
    private mutating func updateGraphicsItems() {
        let fullscreen = GraphicsSlot.fullscreen.rawValue
        let colourDepth = GraphicsSlot.colourDepth.rawValue
        if graphicsValue(.driver) == 1 {
            setGraphicsValue(.fullscreen, 1)
            menus[.graphicsOptions]?.items[fullscreen].flags.insert(.grayed)
            setGraphicsValue(.colourDepth, 1)
        } else {
            menus[.graphicsOptions]?.items[fullscreen].flags.remove(.grayed)
        }
        if graphicsValue(.fullscreen) == 0 || graphicsValue(.driver) == 1 {
            setGraphicsValue(.colourDepth, 0)
            menus[.graphicsOptions]?.items[colourDepth].flags.insert(.grayed)
        } else {
            menus[.graphicsOptions]?.items[colourDepth].flags.remove(.grayed)
        }
        if graphicsValue(.extensions) == 0 && graphicsValue(.textureBits) == 0 { setGraphicsValue(.textureBits, 1) }
        let current = currentVideoOptions
        let initial = initialVideo
        // The opening texture detail is whole; the slider's is compared as it stands.
        let isChanged =
            initial.mode != current.mode || initial.fullscreen != current.fullscreen
            || initial.extensions != current.extensions || Float(initial.textureDetail) != textureDetail
            || initial.lighting != current.lighting || initial.colourDepth != current.colourDepth
            || initial.driver != current.driver || initial.textureBits != current.textureBits
            || initial.geometry != current.geometry || initial.filter != current.filter
        let apply = GraphicsSlot.apply.rawValue
        if isChanged {
            menus[.graphicsOptions]?.items[apply].flags.subtract([.hidden, .inactive])
        } else {
            menus[.graphicsOptions]?.items[apply].flags.formUnion([.hidden, .inactive])
        }
        let match = VideoOptions.presets.firstIndex { preset in
            preset.colourDepth == current.colourDepth && preset.driver == current.driver
                && preset.mode == current.mode && preset.fullscreen == current.fullscreen
                && Float(preset.textureDetail) == textureDetail && preset.lighting == current.lighting
                && preset.geometry == current.geometry && preset.filter == current.filter
        }
        setGraphicsValue(.preset, Int32(match ?? 4))
    }

    /// Stores the graphics choices in the renderer's variables and restarts it (`GraphicsOptions_ApplyChanges`).
    ///
    /// - Parameter event: What happened to the accept button; only choosing it does anything.
    /// - Throws: `EngineError` when a variable can't be set.
    mutating func applyGraphicsChanges(_ event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        let bits: [Float] = [0, 16, 32]
        let textureBits = Int(graphicsValue(.textureBits))
        if bits.indices.contains(textureBits) { try services.setVariableValue("r_texturebits", to: bits[textureBits]) }
        try services.setVariableValue("r_picmip", to: 3 - textureDetail)
        try services.setVariableValue("r_allowExtensions", to: Float(graphicsValue(.extensions)))
        try services.setVariableValue("r_mode", to: Float(graphicsValue(.mode)))
        try services.setVariableValue("r_fullscreen", to: Float(graphicsValue(.fullscreen)))
        let driver = Int(graphicsValue(.driver))
        try services.setVariable(
            "r_glDriver", to: Self.driverLibraries.indices.contains(driver) ? Self.driverLibraries[driver] : "")
        switch graphicsValue(.colourDepth) {
        case 0:
            try services.setVariableValue("r_colorbits", to: 0)
            try services.setVariableValue("r_depthbits", to: 0)
            try services.setVariableValue("r_stencilbits", to: 0)
        case 1:
            try services.setVariableValue("r_colorbits", to: 16)
            try services.setVariableValue("r_depthbits", to: 16)
            try services.setVariableValue("r_stencilbits", to: 0)
        case 2:
            try services.setVariableValue("r_colorbits", to: 32)
            try services.setVariableValue("r_depthbits", to: 24)
        default: break
        }
        try services.setVariableValue("r_vertexLight", to: Float(graphicsValue(.lighting)))
        switch graphicsValue(.geometry) {
        case 2:
            try services.setVariableValue("r_lodBias", to: 0)
            try services.setVariableValue("r_subdivisions", to: 4)
        case 1:
            try services.setVariableValue("r_lodBias", to: 1)
            try services.setVariableValue("r_subdivisions", to: 12)
        default:
            try services.setVariableValue("r_lodBias", to: 1)
            try services.setVariableValue("r_subdivisions", to: 20)
        }
        let mode = graphicsValue(.filter) != 0 ? "GL_LINEAR_MIPMAP_LINEAR" : "GL_LINEAR_MIPMAP_NEAREST"
        try services.setVariable("r_textureMode", to: mode)
        try services.executeText("vid_restart\n", timing: .append)
    }
}
