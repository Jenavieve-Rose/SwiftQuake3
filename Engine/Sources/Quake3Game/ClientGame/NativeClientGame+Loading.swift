// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The icons the loading screen shows as players and items load (the statics of `cg_info.c`).
///
/// ``NativeClientGame`` adds an icon as each player or item loads during `CG_Init`, and the loading screen draws
/// them in rows.
///
/// ```swift
/// loading.itemIcons.append(shader(icon, hasMipmaps: false))
/// ```
struct LoadingIcons: Sendable {
    /// The icons of the players loaded, at most 16 (`loadingPlayerIcons`).
    var playerIcons: [Int32] = []

    /// The icons of the items loaded, at most 26 (`loadingItemIcons`).
    var itemIcons: [Int32] = []

    /// The most player icons shown (`MAX_LOADING_PLAYER_ICONS`).
    static let maximumPlayerIcons = 16

    /// The most item icons shown (`MAX_LOADING_ITEM_ICONS`).
    static let maximumItemIcons = 26
}

extension NativeClientGame {
    /// Shows text on the loading screen and draws it (`CG_LoadingString`, `cg_info.c`).
    ///
    /// - Parameter text: What is loading.
    /// - Throws: `EngineError` when drawing the screen fails.
    mutating func showLoading(_ text: String) throws(EngineError) {
        view.infoScreenText = Self.limited(text, to: 1024)
        try services.updateScreen(in: &self)
    }

    /// Adds an item's icon to the loading screen and shows its name (`CG_LoadingItem`, `cg_info.c`).
    ///
    /// - Parameter number: The item's place in ``GameItem/all``.
    /// - Throws: `EngineError` when drawing the screen fails.
    mutating func showLoadingItem(_ number: Int) throws(EngineError) {
        let item = GameItem.all[number]
        if let icon = item.icon, loading.itemIcons.count < LoadingIcons.maximumItemIcons {
            loading.itemIcons.append(shader(icon, hasMipmaps: false))
        }
        try showLoading(item.pickupName ?? "")
    }

    /// Adds a player's icon to the loading screen, loads a single-player opponent's announcement and shows the
    /// player's name (`CG_LoadingClient`, `cg_info.c`).
    ///
    /// The icon is the model's own, then one in `characters`, then Sarge's; a player with none gets no icon.
    ///
    /// - Parameter client: The player's client number.
    /// - Throws: `EngineError` when drawing the screen fails, or the announcement's name is too long.
    mutating func showLoadingClient(_ client: Int32) throws(EngineError) {
        let information = configurationString(GameConfigurationStrings.players + Int(client))
        if loading.playerIcons.count < LoadingIcons.maximumPlayerIcons {
            var model = Self.limited(Self.value(of: "model", in: information), to: Self.pathCapacity)
            var skin = "default"
            if let slash = model.gameBytes.lastIndex(of: UInt8(ascii: "/")) {
                let bytes = model.gameBytes
                skin = String(gameBytes: bytes[(slash + 1)...])
                model = String(gameBytes: bytes[..<slash])
            }
            var icon = shader(
                Self.limited("models/players/\(model)/icon_\(skin).tga", to: Self.pathCapacity), hasMipmaps: false)
            if icon == 0 {
                icon = shader(
                    Self.limited("models/players/characters/\(model)/icon_\(skin).tga", to: Self.pathCapacity),
                    hasMipmaps: false)
            }
            if icon == 0 {
                icon = shader("models/players/\(Self.defaultModel)/icon_default.tga", hasMipmaps: false)
            }
            if icon != 0 {
                loading.playerIcons.append(icon)
            }
        }
        let personality = Self.limited(Self.value(of: "n", in: information), to: Self.pathCapacity).withoutColourCodes
        if level.gameType == GameType.singlePlayer.rawValue {
            _ = try sound("sound/player/announce/\(personality).wav", isCompressed: true)
        }
        try showLoading(personality)
    }

    /// Returns a value of an info string, or the empty string when the key is absent (`Info_ValueForKey`).
    ///
    /// - Parameters:
    ///   - key: The key, matched without regard to case.
    ///   - information: The info string.
    /// - Returns: The value.
    static func value(of key: String, in information: String) -> String {
        NativeGame.value(of: key, in: information)
    }
}
