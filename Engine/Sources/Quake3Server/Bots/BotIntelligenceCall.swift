// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_public.h (`BOTLIB_AI_*`), server/sv_game.c

/// The bot library's AI calls from the game module: characters, chat, goals, movement, weapons and breeding
/// (`BOTLIB_AI_*`, `g_public.h`).
///
/// The raw value is the system call's number. The AI is chunk 14.7's (`be_ai_*.c`); until it lands each call ends
/// the game's call with a drop naming that chunk.
///
/// ```swift
/// BotIntelligenceCall.initialChat.signature.count  // 11
/// ```
enum BotIntelligenceCall: Int32, CaseIterable, Sendable {
    /// Loads a bot's character (`BOTLIB_AI_LOAD_CHARACTER`): the file and the skill.
    case loadCharacter = 500

    /// Frees a character (`BOTLIB_AI_FREE_CHARACTER`): the handle.
    case freeCharacter = 501

    /// Reads a characteristic as a number (`BOTLIB_AI_CHARACTERISTIC_FLOAT`): the character and the index.
    case characteristicFloat = 502

    /// Reads a characteristic as a number in bounds (`BOTLIB_AI_CHARACTERISTIC_BFLOAT`): the character, the index and
    /// the bounds.
    case boundedCharacteristicFloat = 503

    /// Reads a characteristic as a whole number (`BOTLIB_AI_CHARACTERISTIC_INTEGER`): the character and the index.
    case characteristicInteger = 504

    /// Reads a characteristic as a whole number in bounds (`BOTLIB_AI_CHARACTERISTIC_BINTEGER`): the character, the
    /// index and the bounds.
    case boundedCharacteristicInteger = 505

    /// Reads a characteristic as text (`BOTLIB_AI_CHARACTERISTIC_STRING`): the character, the index, the buffer and its
    /// size.
    case characteristicText = 506

    /// Makes a chat state (`BOTLIB_AI_ALLOC_CHAT_STATE`).
    case allocateChatState = 507

    /// Frees a chat state (`BOTLIB_AI_FREE_CHAT_STATE`): the handle.
    case freeChatState = 508

    /// Queues a message for a bot to read (`BOTLIB_AI_QUEUE_CONSOLE_MESSAGE`): the chat state, the kind and the text.
    case queueConsoleMessage = 509

    /// Removes a queued message (`BOTLIB_AI_REMOVE_CONSOLE_MESSAGE`): the chat state and the message.
    case removeConsoleMessage = 510

    /// Gives the next queued message (`BOTLIB_AI_NEXT_CONSOLE_MESSAGE`): the chat state and the `bot_consolemessage_t`.
    case nextConsoleMessage = 511

    /// Gives the number of queued messages (`BOTLIB_AI_NUM_CONSOLE_MESSAGE`): the chat state.
    case consoleMessageCount = 512

    /// Chooses a chat line of a kind (`BOTLIB_AI_INITIAL_CHAT`): the chat state, the kind, the count and eight texts.
    case initialChat = 513

    /// Chooses a reply to a message (`BOTLIB_AI_REPLY_CHAT`): the chat state, the message, the contexts and eight
    /// texts.
    case replyChat = 514

    /// Gives the length of a bot's chosen line (`BOTLIB_AI_CHAT_LENGTH`): the chat state.
    case chatLength = 515

    /// Says a bot's chosen line (`BOTLIB_AI_ENTER_CHAT`): the chat state, the client and the kind.
    case enterChat = 516

    /// Finds text in text (`BOTLIB_AI_STRING_CONTAINS`): the two texts and whether case counts.
    case stringContains = 517

    /// Matches a message against templates (`BOTLIB_AI_FIND_MATCH`): the text, the `bot_match_t` and the contexts.
    case findMatch = 518

    /// Reads a variable of a match (`BOTLIB_AI_MATCH_VARIABLE`): the match, the variable, the buffer and its size.
    case matchVariable = 519

    /// Makes each run of spaces one space (`BOTLIB_AI_UNIFY_WHITE_SPACES`): the text.
    case unifyWhiteSpaces = 520

    /// Replaces words with their synonyms (`BOTLIB_AI_REPLACE_SYNONYMS`): the text and the contexts.
    case replaceSynonyms = 521

    /// Loads a bot's chat file (`BOTLIB_AI_LOAD_CHAT_FILE`): the chat state, the file and the name.
    case loadChatFile = 522

    /// Sets a bot's gender for chat (`BOTLIB_AI_SET_CHAT_GENDER`): the chat state and the gender.
    case setChatGender = 523

    /// Sets a bot's name for chat (`BOTLIB_AI_SET_CHAT_NAME`): the chat state, the name and the client.
    case setChatName = 524

    /// Clears a goal state (`BOTLIB_AI_RESET_GOAL_STATE`): the handle.
    case resetGoalState = 525

    /// Clears the goals a bot avoids (`BOTLIB_AI_RESET_AVOID_GOALS`): the goal state.
    case resetAvoidGoals = 526

    /// Pushes a goal (`BOTLIB_AI_PUSH_GOAL`): the goal state and the `bot_goal_t`.
    case pushGoal = 527

    /// Pops a goal (`BOTLIB_AI_POP_GOAL`): the goal state.
    case popGoal = 528

    /// Empties the goal stack (`BOTLIB_AI_EMPTY_GOAL_STACK`): the goal state.
    case emptyGoalStack = 529

    /// Prints the goals a bot avoids (`BOTLIB_AI_DUMP_AVOID_GOALS`): the goal state.
    case dumpAvoidGoals = 530

    /// Prints the goal stack (`BOTLIB_AI_DUMP_GOAL_STACK`): the goal state.
    case dumpGoalStack = 531

    /// Gives a goal's name (`BOTLIB_AI_GOAL_NAME`): the number, the buffer and its size.
    case goalName = 532

    /// Gives the goal on top of the stack (`BOTLIB_AI_GET_TOP_GOAL`): the goal state and the `bot_goal_t`.
    case topGoal = 533

    /// Gives the goal under the top (`BOTLIB_AI_GET_SECOND_GOAL`): the goal state and the `bot_goal_t`.
    case secondGoal = 534

    /// Chooses a long-term item goal (`BOTLIB_AI_CHOOSE_LTG_ITEM`): the goal state, the origin, the inventory and the
    /// travel flags.
    case chooseLongTermGoal = 535

    /// Chooses a nearby item goal (`BOTLIB_AI_CHOOSE_NBG_ITEM`): the goal state, the origin, the inventory, the travel
    /// flags, the long-term goal and the time.
    case chooseNearbyGoal = 536

    /// Gives whether a point touches a goal (`BOTLIB_AI_TOUCHING_GOAL`): the origin and the `bot_goal_t`.
    case isTouchingGoal = 537

    /// Gives whether an item goal should be seen but isn't (`BOTLIB_AI_ITEM_GOAL_IN_VIS_BUT_NOT_VISIBLE`): the viewer,
    /// the eye, the angles and the goal.
    case isItemGoalHidden = 538

    /// Finds a level item by name (`BOTLIB_AI_GET_LEVEL_ITEM_GOAL`): the index, the name and the `bot_goal_t`.
    case levelItemGoal = 539

    /// Gives how long a bot avoids a goal (`BOTLIB_AI_AVOID_GOAL_TIME`): the goal state and the number.
    case avoidGoalTime = 540

    /// Finds the level's items (`BOTLIB_AI_INIT_LEVEL_ITEMS`).
    case initialiseLevelItems = 541

    /// Updates the items that entities dropped (`BOTLIB_AI_UPDATE_ENTITY_ITEMS`).
    case updateEntityItems = 542

    /// Loads a bot's item weights (`BOTLIB_AI_LOAD_ITEM_WEIGHTS`): the goal state and the file.
    case loadItemWeights = 543

    /// Frees a bot's item weights (`BOTLIB_AI_FREE_ITEM_WEIGHTS`): the goal state.
    case freeItemWeights = 544

    /// Writes a bot's goal weights (`BOTLIB_AI_SAVE_GOAL_FUZZY_LOGIC`): the goal state and the file.
    case saveGoalFuzzyLogic = 545

    /// Makes a goal state (`BOTLIB_AI_ALLOC_GOAL_STATE`): the client.
    case allocateGoalState = 546

    /// Frees a goal state (`BOTLIB_AI_FREE_GOAL_STATE`): the handle.
    case freeGoalState = 547

    /// Clears a move state (`BOTLIB_AI_RESET_MOVE_STATE`): the handle.
    case resetMoveState = 548

    /// Moves a bot towards a goal (`BOTLIB_AI_MOVE_TO_GOAL`): the `bot_moveresult_t`, the move state, the goal and the
    /// travel flags.
    case moveToGoal = 549

    /// Moves a bot in a direction (`BOTLIB_AI_MOVE_IN_DIRECTION`): the move state, the direction, the speed and the
    /// type.
    case moveInDirection = 550

    /// Clears the links a bot avoids (`BOTLIB_AI_RESET_AVOID_REACH`): the move state.
    case resetAvoidReachabilities = 551

    /// Clears the last link a bot avoids (`BOTLIB_AI_RESET_LAST_AVOID_REACH`): the move state.
    case resetLastAvoidReachability = 552

    /// Gives the area a bot can be reached in (`BOTLIB_AI_REACHABILITY_AREA`): the origin and the client.
    case reachabilityArea = 553

    /// Gives where a bot should look while moving (`BOTLIB_AI_MOVEMENT_VIEW_TARGET`): the move state, the goal, the
    /// travel flags, the distance and the target.
    case movementViewTarget = 554

    /// Makes a move state (`BOTLIB_AI_ALLOC_MOVE_STATE`).
    case allocateMoveState = 555

    /// Frees a move state (`BOTLIB_AI_FREE_MOVE_STATE`): the handle.
    case freeMoveState = 556

    /// Starts a move state (`BOTLIB_AI_INIT_MOVE_STATE`): the handle and the `bot_initmove_t`.
    case initialiseMoveState = 557

    /// Chooses a bot's best weapon (`BOTLIB_AI_CHOOSE_BEST_FIGHT_WEAPON`): the weapon state and the inventory.
    case chooseBestFightWeapon = 558

    /// Describes a weapon (`BOTLIB_AI_GET_WEAPON_INFO`): the weapon state, the weapon and the `weaponinfo_t`.
    case weaponInformation = 559

    /// Loads a bot's weapon weights (`BOTLIB_AI_LOAD_WEAPON_WEIGHTS`): the weapon state and the file.
    case loadWeaponWeights = 560

    /// Makes a weapon state (`BOTLIB_AI_ALLOC_WEAPON_STATE`).
    case allocateWeaponState = 561

    /// Frees a weapon state (`BOTLIB_AI_FREE_WEAPON_STATE`): the handle.
    case freeWeaponState = 562

    /// Clears a weapon state (`BOTLIB_AI_RESET_WEAPON_STATE`): the handle.
    case resetWeaponState = 563

    /// Chooses parents and a child by rank (`BOTLIB_AI_GENETIC_PARENTS_AND_CHILD_SELECTION`): the count, the ranks and
    /// the three choices.
    case geneticParentsAndChild = 564

    /// Breeds a goal state from two (`BOTLIB_AI_INTERBREED_GOAL_FUZZY_LOGIC`): the parents and the child.
    case interbreedGoalFuzzyLogic = 565

    /// Mutates a goal state's weights (`BOTLIB_AI_MUTATE_GOAL_FUZZY_LOGIC`): the goal state and the range.
    case mutateGoalFuzzyLogic = 566

    /// Gives the camping spot after one (`BOTLIB_AI_GET_NEXT_CAMP_SPOT_GOAL`): the number and the `bot_goal_t`.
    case nextCampSpotGoal = 567

    /// Finds a map location by name (`BOTLIB_AI_GET_MAP_LOCATION_GOAL`): the name and the `bot_goal_t`.
    case mapLocationGoal = 568

    /// Gives the number of chat lines of a kind (`BOTLIB_AI_NUM_INITIAL_CHATS`): the chat state and the kind.
    case initialChatCount = 569

    /// Gives a bot's chosen line (`BOTLIB_AI_GET_CHAT_MESSAGE`): the chat state, the buffer and its size.
    case chatMessage = 570

    /// Stops a bot avoiding a goal (`BOTLIB_AI_REMOVE_FROM_AVOID_GOALS`): the goal state and the number.
    case removeFromAvoidGoals = 571

    /// Predicts where an enemy can be seen (`BOTLIB_AI_PREDICT_VISIBLE_POSITION`): the origin, its area, the goal, the
    /// travel flags and the target.
    case predictVisiblePosition = 572

    /// Sets how long a bot avoids a goal (`BOTLIB_AI_SET_AVOID_GOAL_TIME`): the goal state, the number and the time.
    case setAvoidGoalTime = 573

    /// Adds a place a bot avoids (`BOTLIB_AI_ADD_AVOID_SPOT`): the move state, the origin, the radius and the kind.
    case addAvoidSpot = 574

    /// The kinds of the call's argument words in order, as `SV_GameSystemCalls` (`sv_game.c`) reads them: `i` for
    /// `args[n]`, `f` for `VMF(n)` and `a` for `VMA(n)`.
    var signature: String {
        switch self {
        case .allocateChatState, .initialiseLevelItems, .updateEntityItems, .allocateMoveState, .allocateWeaponState: ""
        case .unifyWhiteSpaces: "a"
        case .isTouchingGoal, .mapLocationGoal: "aa"
        case .stringContains, .findMatch: "aai"
        case .loadCharacter: "af"
        case .replaceSynonyms, .reachabilityArea: "ai"
        case .matchVariable, .moveToGoal: "aiai"
        case .predictVisiblePosition: "aiaia"
        case .freeCharacter, .freeChatState, .consoleMessageCount, .chatLength, .resetGoalState, .resetAvoidGoals,
            .popGoal, .emptyGoalStack, .dumpAvoidGoals, .dumpGoalStack, .freeItemWeights, .allocateGoalState,
            .freeGoalState, .resetMoveState, .resetAvoidReachabilities, .resetLastAvoidReachability, .freeMoveState,
            .freeWeaponState, .resetWeaponState:
            "i"
        case .nextConsoleMessage, .pushGoal, .topGoal, .secondGoal, .loadItemWeights, .saveGoalFuzzyLogic,
            .initialiseMoveState, .chooseBestFightWeapon, .loadWeaponWeights, .nextCampSpotGoal, .initialChatCount:
            "ia"
        case .loadChatFile, .levelItemGoal: "iaa"
        case .isItemGoalHidden: "iaaa"
        case .geneticParentsAndChild: "iaaaa"
        case .chooseLongTermGoal: "iaai"
        case .chooseNearbyGoal: "iaaiaf"
        case .moveInDirection, .addAvoidSpot: "iafi"
        case .setChatName, .goalName, .chatMessage: "iai"
        case .initialChat: "iaiaaaaaaaa"
        case .movementViewTarget: "iaifa"
        case .replyChat: "iaiiaaaaaaaa"
        case .mutateGoalFuzzyLogic: "if"
        case .characteristicFloat, .characteristicInteger, .removeConsoleMessage, .setChatGender, .avoidGoalTime,
            .removeFromAvoidGoals:
            "ii"
        case .queueConsoleMessage, .weaponInformation: "iia"
        case .characteristicText: "iiai"
        case .setAvoidGoalTime: "iif"
        case .boundedCharacteristicFloat: "iiff"
        case .enterChat, .interbreedGoalFuzzyLogic: "iii"
        case .boundedCharacteristicInteger: "iiii"
        }
    }
}
