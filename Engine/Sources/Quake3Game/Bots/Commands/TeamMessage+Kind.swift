// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/match.h (`MSG_*`)

extension TeamMessage {
    /// What a matched chat is (`MSG_*`).
    enum Kind: Int32, Sendable, CaseIterable {
        /// A new team leader (`MSG_NEWLEADER`).
        case newLeader = 1

        /// Someone entered the game (`MSG_ENTERGAME`).
        case enterGame = 2

        /// Help someone (`MSG_HELP`).
        case help = 3

        /// Go with someone (`MSG_ACCOMPANY`).
        case accompany = 4

        /// Defend a key area (`MSG_DEFENDKEYAREA`).
        case defendKeyArea = 5

        /// Rush to the base (`MSG_RUSHBASE`).
        case rushBase = 6

        /// Get the enemy flag (`MSG_GETFLAG`).
        case getFlag = 7

        /// Someone becomes the team leader (`MSG_STARTTEAMLEADERSHIP`).
        case startTeamLeadership = 8

        /// Someone stops being the team leader (`MSG_STOPTEAMLEADERSHIP`).
        case stopTeamLeadership = 9

        /// Who is the team leader? (`MSG_WHOISTEAMLAEDER`).
        case whoIsTeamLeader = 10

        /// Wait for someone (`MSG_WAIT`).
        case wait = 11

        /// What are you doing? (`MSG_WHATAREYOUDOING`).
        case whatAreYouDoing = 12

        /// Join a sub-team (`MSG_JOINSUBTEAM`).
        case joinSubteam = 13

        /// Leave a sub-team (`MSG_LEAVESUBTEAM`).
        case leaveSubteam = 14

        /// Create a formation (`MSG_CREATENEWFORMATION`).
        case createNewFormation = 15

        /// Someone's place in a formation (`MSG_FORMATIONPOSITION`).
        case formationPosition = 16

        /// The space between the members of a formation (`MSG_FORMATIONSPACE`).
        case formationSpace = 17

        /// Form a formation (`MSG_DOFORMATION`).
        case doFormation = 18

        /// Stop doing what you were told (`MSG_DISMISS`).
        case dismiss = 19

        /// Camp somewhere (`MSG_CAMP`).
        case camp = 20

        /// Remember a checkpoint (`MSG_CHECKPOINT`).
        case checkpoint = 21

        /// Patrol between key areas (`MSG_PATROL`).
        case patrol = 22

        /// Lead the way (`MSG_LEADTHEWAY`).
        case leadTheWay = 23

        /// Get an item (`MSG_GETITEM`).
        case getItem = 24

        /// Kill someone (`MSG_KILL`).
        case kill = 25

        /// Where are you? (`MSG_WHEREAREYOU`).
        case whereAreYou = 26

        /// Return the flag (`MSG_RETURNFLAG`).
        case returnFlag = 27

        /// What should I do? said to the team leader (`MSG_WHATISMYCOMMAND`).
        case whatIsMyCommand = 28

        /// Which sub-team are you in? (`MSG_WHICHTEAM`).
        case whichTeam = 29

        /// The task a player prefers (`MSG_TASKPREFERENCE`).
        case taskPreference = 30

        /// Attack the enemy base, in Team Arena (`MSG_ATTACKENEMYBASE`).
        case attackEnemyBase = 31

        /// Harvest skulls, in Team Arena (`MSG_HARVEST`).
        case harvest = 32

        /// Kill yourself (`MSG_SUICIDE`).
        case suicide = 33

        /// The speaker (`MSG_ME`).
        case me = 100

        /// Everyone (`MSG_EVERYONE`).
        case everyone = 101

        /// A name followed by more names (`MSG_MULTIPLENAMES`).
        case multipleNames = 102

        /// One name (`MSG_NAME`).
        case name = 103

        /// A key area to patrol (`MSG_PATROLKEYAREA`).
        case patrolKeyArea = 104

        /// A number of minutes (`MSG_MINUTES`).
        case minutes = 105

        /// A number of seconds (`MSG_SECONDS`).
        case seconds = 106

        /// For ever (`MSG_FOREVER`).
        case forever = 107

        /// For a long time (`MSG_FORALONGTIME`).
        case forALongTime = 108

        /// For a while (`MSG_FORAWHILE`).
        case forAWhile = 109

        /// A chat to everyone (`MSG_CHATALL`).
        case chatAll = 200

        /// A chat to the team (`MSG_CHATTEAM`).
        case chatTeam = 201

        /// A chat to one player (`MSG_CHATTELL`).
        case chatTell = 202

        /// A capture-the-flag announcement (`MSG_CTF`).
        case captureTheFlag = 300
    }
}
