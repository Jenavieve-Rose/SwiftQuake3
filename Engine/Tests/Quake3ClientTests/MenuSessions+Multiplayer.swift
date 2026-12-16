// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands

@testable import Quake3Client

extension MenuSession {
    /// Steps that open the main menu, then the server browser.
    static let openBrowser: [MenuSessionStep] = openMain + MenuSessionStep.click(320, 180) + [.frame(16)]

    /// Steps that open the server browser and stop its first refresh, which grays its other controls.
    static let openStoppedBrowser: [MenuSessionStep] = openBrowser + MenuSessionStep.press(.space) + [.frame(16)]

    /// Steps that open the server browser, then the start-server menu.
    static let openStartServer: [MenuSessionStep] = openBrowser + MenuSessionStep.click(448, 448) + [.frame(16)]

    /// Three favourites, set before the browser loads them.
    static let favourites: [MenuSessionStep] = [
        .variable("server1", "10.0.0.1:27960"), .variable("server2", "192.168.1.20:27961"),
        .variable("server3", "q3.example.net"),
    ]

    /// The sessions that need the multiplayer menus and the connection screen (13.7d).
    ///
    /// The client answers no pings and lists no servers until Phase 15 brings the queries, so the browser's
    /// lists are its favourites, which never answer, and local and internet refreshes that time out.
    static let multiplayer: [MenuSession] = connectScreen + browser + startServer

    /// The connection screen in each state, with a failure message, news, the map loading and downloads.
    static let connectScreen: [MenuSession] = [
        MenuSession("the connection screen while disconnected", chunk: "13.7d", steps: [.call(.drawConnectScreen, 0)]),
        MenuSession(
            "the connection screen while connecting", chunk: "13.7d",
            steps: [
                .connecting(
                    server: "q3.example.net:27960", packets: 3,
                    message: "Server is full. Please try again later, or pick another server from the list.",
                    news: "\\motd\\Welcome to Quake III Arena\\challenge\\12"),
                .connection(.connecting), .call(.drawConnectScreen, 0), .connection(.challenging),
                .call(.drawConnectScreen, 0), .connection(.connected), .call(.drawConnectScreen, 0),
                .configurationString(0, "\\mapname\\q3dm17\\sv_hostname\\noname"), .call(.drawConnectScreen, 0),
                .connection(.loading), .call(.drawConnectScreen, 1), .connection(.primed),
                .call(.drawConnectScreen, 1),
            ]),
        MenuSession(
            "the connection screen while downloading", chunk: "13.7d",
            steps: [
                .connecting(server: "localhost", packets: 0, message: "", news: ""), .connection(.connected),
                .variable("cl_downloadName", "maps/q3dm17.pk3"), .variable("cl_downloadSize", "0"),
                .call(.drawConnectScreen, 0), .variable("cl_downloadSize", "2500000"),
                .variable("cl_downloadCount", "1000"), .call(.drawConnectScreen, 0),
                .variable("cl_downloadCount", "1500000"), .variable("cl_downloadTime", "1000"),
                .call(.refresh, 1000), .call(.drawConnectScreen, 0), .call(.refresh, 9000),
                .call(.drawConnectScreen, 0), .variable("cl_downloadSize", "0"), .call(.drawConnectScreen, 0),
                .variable("cl_downloadSize", "1500000000"), .variable("cl_downloadCount", "1200000000"),
                .call(.refresh, 4_000_000), .call(.drawConnectScreen, 0), .call(.refresh, 1_000_500),
                .call(.drawConnectScreen, 0),
            ]),
    ]

    /// The server browser: refreshes, favourites, filters, sorting, removing, PunkBuster and the address menu.
    static let browser: [MenuSession] = [
        MenuSession(
            "the server browser waits out a local refresh", chunk: "13.7d",
            steps: openBrowser + [.frame(100, count: 60)] + MenuSessionStep.click(320, 448) + [.frame(16)]
                + MenuSessionStep.press(.space) + [.frame(16)] + MenuSessionStep.click(64, 448) + [.frame(16)]),
        MenuSession(
            "the server browser lists its favourites", chunk: "13.7d",
            steps: favourites + openStoppedBrowser + MenuSessionStep.click(340, 84) + [.frame(16)]
                + MenuSessionStep.click(340, 84) + [.frame(100, count: 3)] + MenuSessionStep.click(340, 116)
                + [.frame(16)] + MenuSessionStep.click(340, 116) + [.frame(16)] + MenuSessionStep.click(340, 132)
                + [.frame(16)] + MenuSessionStep.click(340, 148) + [.frame(16)] + MenuSessionStep.click(340, 100)
                + [.frame(16)] + MenuSessionStep.click(150, 216) + [.frame(16)] + MenuSessionStep.press(.downArrow)
                + [.frame(16)] + MenuSessionStep.click(576, 240) + [.frame(16)] + MenuSessionStep.click(150, 200)
                + [.frame(16)] + MenuSessionStep.click(498, 110) + [.frame(16)] + MenuSessionStep.click(320, 448)
                + [.frame(16)] + MenuSessionStep.click(150, 200) + MenuSessionStep.click(576, 448)),
        MenuSession(
            "the server browser deletes favourites and asks the internet", chunk: "13.7d",
            steps: favourites + openStoppedBrowser + MenuSessionStep.click(340, 84) + MenuSessionStep.click(340, 84)
                + [.frame(16)] + MenuSessionStep.click(150, 200) + MenuSessionStep.press(.delete) + [.frame(16)]
                + MenuSessionStep.press(.delete) + [.frame(16)] + MenuSessionStep.click(340, 84) + [.frame(16)]
                + MenuSessionStep.click(340, 84) + [.frame(16)] + MenuSessionStep.click(340, 100) + [.frame(16)]
                + MenuSessionStep.click(340, 84) + [.frame(100, count: 60)] + MenuSessionStep.press(.escape)
                + [.frame(16)]),
        MenuSession(
            "the server browser turns PunkBuster on and off", chunk: "13.7d",
            steps: [.variable("cl_punkbuster", "1")] + openStoppedBrowser + MenuSessionStep.click(530, 148)
                + [.frame(16)] + MenuSessionStep.press(KeyCode("y")) + [.frame(16)] + MenuSessionStep.click(530, 148)
                + [.frame(16)] + MenuSessionStep.press(KeyCode("n")) + [.frame(16)]
                + [.variable("cl_punkbuster", "0")] + MenuSessionStep.click(530, 148) + [.frame(16)]
                + MenuSessionStep.press(KeyCode("y")) + [.frame(16)]),
        MenuSession(
            "the address menu goes back", chunk: "13.7d",
            steps: openStoppedBrowser + MenuSessionStep.click(192, 448) + [.frame(16)] + MenuSessionStep.click(300, 224)
                + MenuSessionStep.type("q3.example.net") + [.frame(16)] + MenuSessionStep.click(64, 448)
                + [.frame(16)]),
        MenuSession(
            "the address menu connects", chunk: "13.7d",
            steps: openBrowser + MenuSessionStep.click(192, 448) + [.frame(16)] + MenuSessionStep.click(300, 224)
                + MenuSessionStep.type("q3.example.net") + MenuSessionStep.click(230, 254)
                + MenuSessionStep.press(.backspace) + MenuSessionStep.type("1") + [.frame(16)]
                + MenuSessionStep.click(576, 448)),
    ]

    /// The start-server menu, the server options and the bot choice, for each game type.
    static let startServer: [MenuSession] = [
        MenuSession(
            "a free-for-all server starts with the map's bots", chunk: "13.7d",
            steps: openStartServer + MenuSessionStep.click(355, 416) + [.frame(16)] + MenuSessionStep.click(380, 150)
                + [.frame(16)] + MenuSessionStep.click(290, 416) + [.frame(16)] + MenuSessionStep.click(250, 290)
                + [.frame(16)] + MenuSessionStep.click(576, 448) + [.frame(16)] + MenuSessionStep.click(170, 84)
                + MenuSessionStep.click(60, 216) + MenuSessionStep.click(60, 136) + [.frame(16)]
                + MenuSessionStep.click(480, 276)
                + MenuSessionStep.type("5") + [.frame(16)] + MenuSessionStep.click(480, 330) + [.frame(16)]
                + MenuSessionStep.click(480, 330) + [.frame(16)] + MenuSessionStep.click(576, 448)),
        MenuSession(
            "a team server swaps a bot", chunk: "13.7d",
            steps: openStartServer + MenuSessionStep.click(320, 372) + [.frame(16)]
                + MenuSessionStep.click(250, 150) + MenuSessionStep.click(576, 448) + [.frame(16)]
                + MenuSessionStep.click(60, 136) + [.frame(16)] + MenuSessionStep.click(140, 138) + [.frame(16)]
                + MenuSessionStep.click(355, 456) + [.frame(16)] + MenuSessionStep.click(290, 456) + [.frame(16)]
                + MenuSessionStep.click(282, 198) + [.frame(16)] + MenuSessionStep.click(576, 448)
                + [.frame(16, count: 2)] + MenuSessionStep.click(60, 156) + [.frame(16)]
                + MenuSessionStep.click(140, 158) + [.frame(16)] + MenuSessionStep.click(64, 448) + [.frame(16)]
                + MenuSessionStep.click(250, 136) + [.frame(16)] + MenuSessionStep.click(576, 448)),
        MenuSession(
            "tournament and capture the flag servers", chunk: "13.7d",
            steps: openStartServer + MenuSessionStep.click(320, 372) + MenuSessionStep.click(320, 372)
                + [.frame(16)] + MenuSessionStep.click(576, 448) + [.frame(16)] + MenuSessionStep.click(64, 448)
                + [.frame(16)] + MenuSessionStep.click(320, 372) + [.frame(16)] + MenuSessionStep.click(380, 150)
                + MenuSessionStep.click(576, 448) + [.frame(16)] + MenuSessionStep.click(480, 330) + [.frame(16)]
                + MenuSessionStep.click(576, 448)),
    ]
}
