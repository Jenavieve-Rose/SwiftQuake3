# SPDX-License-Identifier: GPL-2.0-or-later
"""The steps of the bots' chat (be_ai_chat.c), for idcapture.py: made-up files for `bots-chat.txt` and the retail
steps for `retail-bot-chat.tsv` (T14.5). The verbs are Reference/id/bots_chat.c's.

The made-up files have every kind of synonym, random string, match template, reply chat and initial chat, and every
mistake id's loaders report; the steps load them, dump what was read, find matches, build opening lines and replies
with drawn random numbers, and run the console queues. The retail steps read the retail `syn.c`, `rnd.c`, `match.c`
and `rchat.c` with `bot_developer` set, so every line is checked, load every chat of every `bots/*_t.c`, build a line
of each kind three times, and reply to a list of messages.
"""
import re

from collision import escaped

SEP = '\t'

SYNONYMS = '''#define CONTEXT_A 1
#define CONTEXT_B 2
#define CONTEXT_C 4
CONTEXT_A
{
	[("Rocket Launcher", 1), ("rl", 0.5), ("rocket", 0)]
	[("hello", 1), ("hi", 2), ("hey", 0.5)]
	CONTEXT_B
	{
		[("you", 1), ("u", 1), ("ya", 3)]
	}
}
CONTEXT_C
{
	[("Big Gun", 1), ("bfg", 1), ("gun", 0)]
	[("a b", 1), ("ab", 1)]
}
'''

RANDOM = '''#define FRIEND 0
GREETING = {
	"hello";
	"hi there";
	"greetings, ", 0, "!";
}
NAMES = {
	"Alpha";
	"Beta";
	GREETING, " friend";
	"~Gamma~";
}
WEAPON = {
	"rail";
}
EMPTYISH = {
	"", "";
}
'''

MATCH = '''#define MSG_HELLO 1
#define MSG_HELP 2
#define MSG_KILL 3
#define MTCONTEXT_A 1
#define MTCONTEXT_B 2
MTCONTEXT_A
{
	0, " entered the game" = (MSG_HELLO, 0);
	"(", 0, "): help ", 1, " near "|" at ", "the "|"", 2 = (MSG_HELP, 3);
	"hello"|"hi"|"hey", " ", 0 = (MSG_HELLO, 1);
	"exactly this" = (9, 9);
}
MTCONTEXT_B
{
	"kill ", 0 = (MSG_KILL, 0);
	0, " killed ", 1, " with ", 2 = (6, 7);
	0, " says: ", 1 = (8, 0);
}
'''

REPLIES = '''#define WEAPON_KEY "rail"
["hello", "hi", !"bye"] = 5
{
	"hello yourself, ", 0, "!";
	"hi ", 1;
	"hey";
}
[name, "how are you"] = 7
{
	"I'm fine, ", 0, ".";
	"good, ", NAMES;
}
[female, "pretty"] = 6
{
	"thanks";
}
[male, "pretty"] = 6
{
	"I'm handsome";
}
[it, "pretty"] = 6
{
	"I'm a machine";
}
[<"Alpha", "Beta">, "who"] = 4
{
	"I know ", 0;
}
[("give me ", 0), "please"] = 8
{
	"no ", 0, ", I won't give you anything";
}
[&"zz", ("abc")] = 1
{
	"zz";
}
["hello there", !"hello"] = 2
{
	"there";
}
[("say ", 0), !"say"] = 2
{
	"said";
}
[&"must", !"not"] = 3
{
	"prefixed";
}
["one", WEAPON_KEY] = 2.5
{
	"a ~tilde~ line ", WEAPON;
	"line with ", NAMES, " and ", UNKNOWN;
}
'''

INITIAL = '''chat "alpha"
{
	type "game_enter"
	{
		"hello ", 0, ", I'm ", 1;
		"~welcome ~to ", 2, "!";
		GREETING, ", ", 0;
	}
	type "kill_rail"
	{
		"railed ", 0, " with my ", 1;
		"what a shot";
	}
	type "random"
	{
		"x", NAMES, "y";
		"z", MISSING, "w";
		"bad \x01q escape";
	}
}
chat "beta"
{
	type "game_enter"
	{
		"beta here";
	}
}
'''

# The bad files: each with the mistake it shows.
BAD_FILES = {
    'syn_level.c': '1 { 2 { 3 { 4 { 5 { 6 { 7 { 8 { 9 { 10 { 11 { 12 { 13 { 14 { 15 { 16 { 17 { 18 { 19 { 20 { 21 { 22 { '
                   '23 { 24 { 25 { 26 { 27 { 28 { 29 { 30 { 31 { 32 { 33 { } } } } } } } } } } } } } } } } } } } } } } } } } '
                   '} } } } } } } }\n',
    'syn_close.c': '1 { [("a", 1), ("b", 1)] } }\n',
    'syn_empty.c': '1 { [("", 1), ("b", 1)] }\n',
    'syn_one.c': '1 { [("a", 1)] }\n',
    'syn_token.c': '1 { foo }\n',
    'syn_brace.c': '1 [("a", 1), ("b", 1)]\n',
    'syn_weight.c': '1 { [("a", x), ("b", 1)] }\n',
    'rnd_name.c': '"quoted" = { "a"; }\n',
    'rnd_brace.c': 'NAME { "a"; }\n',
    'rnd_component.c': 'NAME = { "a", 1.5; }\n',
    'rnd_long.c': 'NAME = { "' + 'x' * 250 + '", "' + 'y' * 10 + '"; }\n',
    'rnd_comma.c': 'NAME = { "a" "b"; }\n',
    'match_context.c': 'foo { "a" = (1, 0); }\n',
    'match_variables.c': '1 { 0, "a", 1, "b", 2, "c", 3, "d", 4, "e", 5, "f", 6, "g", 7, "h", 8 = (1, 0); }\n',
    'match_adjacent.c': '1 { 0, 1 = (1, 0); }\n',
    'match_token.c': '1 { 1.5 = (1, 0); }\n',
    'match_alternative.c': '1 { "a"| 3 = (1, 0); }\n',
    'match_type.c': '1 { "a" = (x, 0); }\n',
    'match_end.c': '1 { "a" = (1, 0) }\n',
    'match_brace.c': '1 "a" = (1, 0);\n',
    'rchat_bracket.c': '"a" = 1 { "b"; }\n',
    'rchat_names.c': '[<"a", 1>] = 1 { "b"; }\n',
    'rchat_names_end.c': '[<"a", "b"] = 1 { "b"; }\n',
    'rchat_key.c': '[1] = 1 { "b"; }\n',
    'rchat_priority.c': '["a"] = x { "b"; }\n',
    'rchat_brace.c': '["a"] = 1 "b";\n',
    'rchat_line.c': '["a"] = 1 { "b", 1.5; }\n',
    'rchat_match.c': '[("a", 0, 1)] = 1 { "b"; }\n',
    'rchat_empty.c': '',
}

BAD_CHATS = {
    'bots/bad_type_t.c': 'chat "x" { kind "a" { "b"; } }\n',
    'bots/bad_name_t.c': 'chat x { }\n',
    'bots/bad_brace_t.c': 'chat "x" type\n',
    'bots/bad_typename_t.c': 'chat "x" { type a { "b"; } }\n',
    'bots/bad_line_t.c': 'chat "x" { type "a" { "b", 2.5; } }\n',
    'bots/bad_definition_t.c': 'other "x" { }\n',
    'bots/skip_t.c': 'chat "other" { type "a" { "b" { } "c"; } }\nchat "x" { type "a" { "found"; } }\n',
    'bots/open_t.c': 'chat "other" { type "a" {\n',
}


def step(*fields):
    """A script line of the fields, each escaped."""
    return SEP.join(escaped(field.encode('latin-1')) if isinstance(field, str) else str(field) for field in fields)


def loose(name, text):
    """A `loose` line making a file below `botfiles`."""
    return step('loose', f'data/baseq3/botfiles/{name}', '=' + text)


def variables(*values):
    """Eight variable fields, `-` for each one not given (NULL)."""
    return list(values) + ['-'] * (8 - len(values))


def load_steps():
    """Loading every file, good and bad, with its dump, and setting up twice so loads repeat."""
    steps = ['chatdeveloper\t1', 'chatsetup', 'chatdump', 'chatshutdown', 'chatsetup', 'chatdump']
    for name in BAD_FILES:
        kind = name.split('_')[0]
        variable = {'syn': 'synfile', 'rnd': 'rndfile', 'match': 'matchfile', 'rchat': 'rchatfile'}[kind]
        steps += ['chatshutdown', step('botvar', variable, name), 'chatsetup', 'chatdump',
                  step('botvar', variable, {'syn': 'syn.c', 'rnd': 'rnd.c', 'match': 'match.c',
                                            'rchat': 'rchat.c'}[kind])]
    steps += ['chatshutdown', step('botvar', 'synfile', 'missing.c'), step('botvar', 'nochat', '1'), 'chatsetup',
              'chatdump', step('botvar', 'synfile', 'syn.c'), step('botvar', 'nochat', '0'), 'chatshutdown',
              'chatdeveloper\t0', 'chatsetup']
    return steps


def text_steps():
    """Matches, synonyms, white space and searches."""
    steps = []
    for context, message in [(1, 'Visor entered the game'), (3, '(Sarge): help Visor near the Rocket Launcher'),
                             (1, '(Sarge): help Visor at Quad\n\n'), (1, 'HI there friend'), (2, 'kill everyone'),
                             (2, 'Sarge killed Visor with a rail'), (2, 'Sarge says: hi says: there'),
                             (1, 'exactly this'), (1, 'exactly this and more'), (0, 'Visor entered the game'),
                             (2, 'nothing fits'), (4294967295, 'Visor killed Sarge with  killed  with x'),
                             (3, ''), (3, 'kill ' + 'x' * 240)]:
        steps.append(step('chatmatch', context, message))
        steps += [step('chatvariable', variable, size) for variable, size in ((0, 1024), (1, 3), (2, 1))]
    steps += [step('chatvariable', -1, 16), step('chatvariable', 8, 16)]
    for context, text in [(1, 'I have an rl, hi!'), (3, 'hey you u ya'), (2, 'hey you'), (4, 'gun bfg ab a b abab'),
                          (5, 'rl hi bfg'), (0, 'rl'), (4294967295, 'this rlx hi-hi rl.'), (1, 'RL Rl rocket')]:
        steps.append(step('chatsyn', context, text))
    for text in ['  a   b  ', '\t\ta\n\nb\t', '', '   ', 'one']:
        steps.append(step('chatunify', text))
    for case, text, part in [(0, 'Hello World', 'world'), (1, 'Hello World', 'world'), (1, 'abc', ''),
                             (0, 'abc', 'abcd'), (0, 'aaab', 'aab')]:
        steps.append(step('chatcontains', case, text, part))
    return steps


def state_steps():
    """Chat states, chat files and the console queues.

    Each chat file goes into a fresh state: id's BotLoadChatFile frees the chat a state holds even when it is kept
    for other bots, which a later load or the shutdown then uses after it was freed (DIFFERENCES.md).
    """
    steps = ['chatalloc', 'chatalloc', 'chatfree\t2', 'chatfree\t2', 'chatfree\t0', 'chatfree\t65', 'chatalloc',
             step('chatfile', 1, 'bots/alpha_t.c', 'alpha'), 'chatchat\t1',
             step('chatfile', 9, 'bots/alpha_t.c', 'alpha'), 'chatchat\t9', 'chatchat\t0']
    loads = [('bots/alpha_t.c', 'alpha'), ('bots/alpha_t.c', 'beta'), ('bots/alpha_t.c', 'ALPHA'),
             ('bots/alpha_t.c', 'gamma'), ('bots/missing_t.c', 'x')] + [(name, 'x') for name in BAD_CHATS]
    for file, name in loads:
        steps += [step('chatfile', 2, file, name), 'chatchat\t2', 'chatfree\t2', 'chatalloc']
    steps += [step('botvar', 'bot_reloadcharacters', '1'), 'chatdeveloper\t1',
              step('chatfile', 2, 'bots/alpha_t.c', 'alpha'), 'chatchat\t2', 'chatfree\t2', 'chatalloc',
              step('botvar', 'bot_reloadcharacters', '0'), 'chatdeveloper\t0']
    steps += ['chattime\t1.5', step('chatqueue', 1, 3, 'first message'), 'chattime\t2.25',
              step('chatqueue', 1, 4, 'second'), step('chatqueue', 1, 5, 'third'), 'chatcount\t1', 'chatnext\t1',
              'chatremove\t1\t2', 'chatcount\t1', 'chatnext\t1', 'chatremove\t1\t1', 'chatnext\t1',
              'chatremove\t1\t7', 'chatremove\t1\t3', 'chatnext\t1', 'chatcount\t1', 'chatnext\t3',
              step('chatqueue', 3, 1, 'x'), 'chatcount\t0', 'chatcount\t2']
    steps += [step('chatqueue', 1, 0, f'message {number}') for number in range(4)] + [
        'chatcount\t1', 'chatfree\t1', 'chatalloc', 'chatcount\t1']
    return steps


def line_steps():
    """Opening lines, replies, the bot's line and the commands that send it."""
    steps = ['botrandom\t11', 'chatalloc', step('chatfile', 3, 'bots/alpha_t.c', 'alpha'),
             step('chatname', 3, 'Sarge', 4), step('chatgender', 3, 2)]
    for kind in ['game_enter', 'GAME_ENTER', 'kill_rail', 'random', 'missing']:
        steps.append(step('chatnum', 3, kind))
        for draw in range(4):
            steps.append(step('chatinitial', 3, kind, 3 if draw % 2 else 0,
                              *variables('Visor', 'Rocket Launcher', 'q3dm1')[:8 - draw] + ['-'] * draw))
            steps += ['chatlength\t3']
    steps += [step('chatinitial', 3, 'game_enter', 0, *variables('V' * 150, 'W' * 100)), 'chatlength\t3',
              step('chatinitial', 9, 'game_enter', 0, *variables()), 'chatnum\t9\tgame_enter']
    steps += [step('chatinitial', 3, 'game_enter', 0, *variables('Visor')), step('chatenter', 3, 1, 0),
              step('chatinitial', 3, 'game_enter', 0, *variables('Visor')), step('chatenter', 3, 1, 1),
              step('chatinitial', 3, 'game_enter', 0, *variables('Visor')), step('chatenter', 3, 6, 2),
              step('chatinitial', 3, 'game_enter', 0, *variables('Visor')), step('chatenter', 3, 6, 7),
              step('chatenter', 3, 1, 0), step('chatinitial', 3, 'game_enter', 0, *variables('Visor')),
              step('chatget', 3, 1024), step('chatinitial', 3, 'kill_rail', 0, *variables('a~b', 'c')),
              step('chatget', 3, 5), step('chatget', 3, 1), step('botvar', 'bot_testichat', '1'),
              step('chatinitial', 3, 'game_enter', 0, *variables('Visor')), step('chatenter', 3, 1, 0),
              step('botvar', 'bot_testichat', '0'), step('chatenter', 9, 1, 0)]
    time = 10.0
    for gender in (2, 1, 0, 5):
        steps.append(step('chatgender', 3, gender))
        for message in ['hello everyone', 'hi Sarge, how are you', 'you look pretty', 'Alpha, who is that',
                        'give me the rail please', 'hello there', 'bye hello', 'one rail', 'one Rail', 'none here',
                        'must not', 'zz abc', 'say what']:
            time += 7.5
            steps += [step('chattime', time),
                      step('chatreply', 3, message, 1, 3, *variables('Visor', 'rl hi')), 'chatlength\t3']
    steps += [step('chatreply', 9, 'hello', 1, 1, *variables()), step('botvar', 'bot_testrchat', '1'),
              step('chatreply', 3, 'hello', 1, 1, *variables('Visor')), step('botvar', 'bot_testrchat', '0'),
              'chatfree\t3', 'chatfree\t1', 'chatshutdown', 'chatnext\t64',
              step('botvar', 'max_messages', '2'), 'chatsetup', 'chatalloc',
              *[step('chatqueue', 1, 0, f'full {number}') for number in range(3)], 'chatcount\t1', 'chatnext\t1',
              'chatalloc', 'chatalloc', 'chatfree\t1', 'chatshutdown']
    return steps


def script():
    """The capture script of `bots-chat.txt`."""
    lines = ['# SPDX-License-Identifier: GPL-2.0-or-later',
             "# The bots' chat (be_ai_chat.c) on made-up files; made by bots_chat.py, see bots_chat.c for the verbs.",
             step('loose', 'data/baseq3/default.cfg', '=unbindall\n'), loose('syn.c', SYNONYMS), loose('rnd.c', RANDOM),
             loose('match.c', MATCH), loose('rchat.c', REPLIES), loose('bots/alpha_t.c', INITIAL)]
    lines += [loose(name, text) for name, text in {**BAD_FILES, **BAD_CHATS}.items()]
    lines += ['force\tfs_basepath\tdata', 'force\tfs_homepath\thome', 'mount', 'botrandom\t5']
    lines += load_steps() + text_steps() + state_steps() + line_steps()
    return '\n'.join(lines) + '\n'


# The kinds of line the retail chat files have, an unknown one and one in another case.
RETAIL_KINDS = ['damaged_nokill', 'death_bfg', 'death_cratered', 'death_drown', 'death_gauntlet', 'death_insult',
                'death_lava', 'death_praise', 'death_rail', 'death_slime', 'death_suicide', 'death_telefrag',
                'enemy_suicide', 'game_enter', 'game_exit', 'hit_nodeath', 'hit_nokill', 'hit_talking', 'kill_Rail',
                'kill_gauntlet', 'kill_insult', 'kill_praise', 'kill_rail', 'kill_suicide', 'kill_telefrag',
                'level_end', 'level_end_lose', 'level_end_victory', 'level_start', 'random_insult', 'random_misc',
                'no_such_kind', 'GAME_ENTER']

# Messages for the retail match templates, with the contexts to try (match.h's MTCONTEXT_*).
RETAIL_MATCHES = [
    (2, 'Visor entered the game'), (4, '(Visor) red base: help Sarge near the Rocket Launcher'),
    (4, '(Visor): Sarge help me'), (4, '(Visor): get the flag'), (4, '(Visor) mid: go capture the blue flag'),
    (4, '(Visor): defend the base'), (4, '(Visor): Sarge camp near the Railgun for 3 minutes'),
    (4, '(Visor): patrol from red base to blue base'), (4, '(Visor): who is the leader'),
    (4, '(Visor): I am the leader'), (4, '(Visor): Sarge what is your task'), (4, '(Visor): I have the flag'),
    (4, '(Visor): return the flag'), (4, '(Visor): Sarge go to the Quad'), (4, '(Visor): kill Doom'),
    (4, '(Visor): Sarge lead the way'), (4, '(Visor): dismissed'), (8, '3 minutes'), (8, 'ten seconds'),
    (16, 'Sarge'), (32, 'Sarge and Doom'), (64, 'red base'), (128, 'Visor: hello there'),
    (128, 'Visor: you are abnormal'), (256, 'red flag'), (4294967295, 'Visor: hi'),
    (4294967295, 'something nobody says'), (4294967295, 'Visor killed Sarge with a rail')]

# Messages for the retail reply chats.
RETAIL_REPLIES = ['hello', 'you are abnormal', 'what about it', 'I accept', 'that was an accident',
                  'Sarge you are stupid', 'how are you Sarge', 'nice rocket launcher', 'I hate you', 'go away',
                  'lol', 'gg', 'where are you', 'who are you', 'you suck', 'thanks', 'bye', 'hi there everyone',
                  'are you a bot', 'nothing to say here']


def chat_names(text):
    """The names of the chats a chat file holds, in order."""
    return re.findall(rb'chat\s+"([^"]*)"', text)


def retail_steps(chat_files):
    """The steps for the retail files: `chat_files` maps each `botfiles/bots/*_t.c` entry to its bytes."""
    steps = ['botrandom\t1', 'chatdeveloper\t1', 'chatsetup', 'chatdump', 'chatdeveloper\t0']
    steps += [step('chatmatch', context, message) for context, message in RETAIL_MATCHES]
    steps += ['chattime\t1']
    for name in sorted(chat_files, key=str.lower):
        file = name[len('botfiles/'):]
        for chat in chat_names(chat_files[name]):
            chat = chat.decode('latin-1')
            steps += ['chatalloc', step('chatfile', 1, file, chat), 'chatchat\t1', step('chatname', 1, chat, 2)]
            for kind in RETAIL_KINDS:
                steps.append(step('chatnum', 1, kind))
                steps += [step('chatinitial', 1, kind, 0, *variables('Visor', 'Rocket Launcher', 'q3dm1', '3',
                                                                      'Sarge', 'red', 'flag')) for _ in range(3)]
            steps += ['chatfree\t1']
    steps += ['chatalloc', step('chatfile', 1, 'bots/sarge_t.c', 'sarge'), step('chatname', 1, 'Sarge', 2)]
    time = 1.0
    for gender in (2, 1, 0):
        steps.append(step('chatgender', 1, gender))
        for message in RETAIL_REPLIES:
            time += 13.0
            steps += [step('chattime', time), step('chatreply', 1, message, 128, 16, *variables('Visor', 'gg'))]
    return steps + ['chatfree\t1', 'chatshutdown']
