// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The difficulty menu's controls, as their `id`s in `ui_spskill.c`.
///
/// The five skills have the `id`s from ``baby`` to ``nightmare`` in order.
///
/// ```swift
/// let skill = identifier - SkillMenuItem.baby.rawValue + 1
/// ```
enum SkillMenuItem: Int32 {
    /// I Can Win, skill 1 (`ID_BABY`).
    case baby = 10

    /// NIGHTMARE!, skill 5 (`ID_NIGHTMARE`).
    case nightmare = 14

    /// Back (`ID_BACK`).
    case back = 15

    /// Fight, which starts the level (`ID_FIGHT`).
    case fight = 16
}

extension NativeUserInterface {
    /// The place of the first skill among the difficulty menu's items.
    static let skillsIndex = 2

    /// The place of the skill's mark among the difficulty menu's items.
    static let skillPictureIndex = 7

    /// Opens the difficulty menu for a level, with the cursor on Fight (`UI_SPSkillMenu` and
    /// `UI_SPSkillMenu_Init`, `ui_spskill.c`).
    ///
    /// The current skill is white and the others red, with the skill's mark below; skill 5 is announced.
    ///
    /// ```swift
    /// try singlePlayerSkillMenu(levelMenu.selectedArena)
    /// ```
    ///
    /// - Parameter arena: The level's info, which Fight starts.
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func singlePlayerSkillMenu(_ arena: InfoString?) throws(EngineError) {
        skillMenu = SkillMenuState()
        menus[.singlePlayerSkill] = MenuFramework(key: .singlePlayerSkill, isFullscreen: true)
        try cacheSinglePlayerSkillMenu()
        var frame = MenuItem(type: .bitmap, name: MenuArt.cutFrame, x: 142, y: 118)
        frame.flags = [.leftJustify, .inactive]
        frame.bitmap.width = 359
        frame.bitmap.height = 256
        var banner = MenuItem(type: .bannerText, x: 320, y: 16)
        banner.flags = .centreJustify
        banner.text = MenuText(string: "DIFFICULTY", style: .centre, colour: Self.colourWhite)
        var items = [frame, banner]
        let skills = ["I Can Win", "Bring It On", "Hurt Me Plenty", "Hardcore", "NIGHTMARE!"]
        for (index, (title, y)) in zip(skills, [Int32(170), 198, 227, 255, 283]).enumerated() {
            var skill = MenuItem(type: .proportionalText, x: 320, y: y)
            skill.flags = [.centreJustify, .pulseIfFocus]
            skill.callback = .singlePlayerSkill
            skill.identifier = SkillMenuItem.baby.rawValue + Int32(index)
            skill.text = MenuText(string: title, style: .centre, colour: Self.colourRed)
            items.append(skill)
        }
        var mark = MenuItem(type: .bitmap, x: 320 - 64, y: 368)
        mark.flags = [.leftJustify, .inactive]
        mark.bitmap.width = 128
        mark.bitmap.height = 96
        items.append(mark)
        items.append(
            button(
                "menu/art/back_0.tga", focus: "menu/art/back_1.tga", identifier: SkillMenuItem.back.rawValue,
                callback: .singlePlayerSkill, onRight: false))
        items.append(
            button(
                "menu/art/fight_0", focus: "menu/art/fight_1", identifier: SkillMenuItem.fight.rawValue,
                callback: .singlePlayerSkill, onRight: true))
        for item in items { try addItem(item, to: .singlePlayerSkill) }
        let skill = Int32(truncating: min(max(services.variableValue("g_spSkill"), 1), 5))
        setSkillColour(skill, Self.colourWhite)
        menus[.singlePlayerSkill]?.items[Self.skillPictureIndex].bitmap.shader =
            skillMenu.skillPictures[Int(skill) - 1]
        if skill == 5 { try services.startLocalSound(skillMenu.nightmareSound, channel: Self.announcerChannel) }
        skillMenu.arena = arena
        try pushMenu(.singlePlayerSkill)
        try setCursor(of: .singlePlayerSkill, to: Self.skillPictureIndex + 2)
    }

    /// Colours a skill's choice; a skill outside 1 to 5 changes nothing (`SetSkillColor`, `ui_spskill.c`).
    ///
    /// - Parameters:
    ///   - skill: The skill, 1 to 5.
    ///   - colour: The colour.
    private mutating func setSkillColour(_ skill: Int32, _ colour: SIMD4<Float>) {
        guard (1...5).contains(skill) else { return }
        menus[.singlePlayerSkill]?.items[Self.skillsIndex + Int(skill) - 1].text.colour = colour
    }

    /// Chooses a skill, starts the level, or closes the menu, stopping the announcement (the events of
    /// `ui_spskill.c`).
    ///
    /// - Parameters:
    ///   - identifier: The control's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when a variable, a sound, the menu or starting the level fails.
    mutating func singlePlayerSkillEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        switch SkillMenuItem(rawValue: identifier) {
        case .fight: try startSinglePlayerArena(skillMenu.arena)
        case .back:
            try services.startLocalSound(skillMenu.silenceSound, channel: Self.announcerChannel)
            try popMenu()
        default:
            let first = SkillMenuItem.baby.rawValue
            guard (first...SkillMenuItem.nightmare.rawValue).contains(identifier) else { return }
            setSkillColour(Int32(truncating: services.variableValue("g_spSkill")), Self.colourRed)
            let skill = identifier - first + 1
            try services.setVariableValue("g_spSkill", to: Float(skill))
            setSkillColour(skill, Self.colourWhite)
            menus[.singlePlayerSkill]?.items[Self.skillPictureIndex].bitmap.shader =
                skillMenu.skillPictures[Int(skill) - 1]
            let isNightmare = identifier == SkillMenuItem.nightmare.rawValue
            try services.startLocalSound(
                isNightmare ? skillMenu.nightmareSound : skillMenu.silenceSound, channel: Self.announcerChannel)
        }
    }

    /// Stops the announcement on Escape or the right mouse button, then handles the key as any menu does
    /// (`UI_SPSkillMenu_Key`, `ui_spskill.c`).
    ///
    /// - Parameter key: The key's number.
    /// - Returns: The sound to play.
    /// - Throws: `EngineError` when the sound or the key's work fails.
    mutating func singlePlayerSkillKey(_ key: Int32) throws(EngineError) -> Int32 {
        if key == KeyNumber.mouse2 || key == KeyNumber.escape {
            try services.startLocalSound(skillMenu.silenceSound, channel: Self.announcerChannel)
        }
        return try defaultKey(.singlePlayerSkill, key: key)
    }

    /// Starts a single-player level: at least eight clients, the level remembered in `ui_spSelection`, then
    /// `spmap` (`UI_SPArena_Start`, `ui_sparena.c`).
    ///
    /// The training level is remembered as -4 and the final as the first level past the tiers.
    ///
    /// ```swift
    /// case .fight: try startSinglePlayerArena(skillMenu.arena)
    /// ```
    ///
    /// - Parameter arena: The level's info, or `nil`, read as empty.
    /// - Throws: `EngineError` when a variable or the command fails.
    func startSinglePlayerArena(_ arena: InfoString?) throws(EngineError) {
        if Int32(truncating: services.variableValue("sv_maxclients")) < 8 {
            try services.setVariableValue("sv_maxclients", to: 8)
        }
        var level = (arena?.value(forKey: "num") ?? "").bytecodeInteger
        let special = arena?.value(forKey: "special") ?? ""
        if special.matchesIgnoringCase("training") {
            level = -4
        } else if special.matchesIgnoringCase("final") {
            level = singlePlayerTierCount * GameInformation.arenasPerTier
        }
        try services.setVariableValue("ui_spSelection", to: Float(level))
        try services.executeText("spmap \(arena?.value(forKey: "map") ?? "")\n", timing: .append)
    }
}
