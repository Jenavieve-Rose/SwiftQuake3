/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for the bots' chat (be_ai_chat.c). Design-doc chunk 14.7, test
T14.5.

    chatsetup                       BotSetupChatAI, then `setup` and its status
    chatshutdown                    BotShutdownChatAI
    chatdump                        the synonyms, random strings, match templates and reply chats, as rows
    chatdeveloper <value>           sets bot_developer, which BotLibSetup reads from the variable of that name
    chattime <seconds>              sets the AAS time (aasworld.time) that messages and lines are stamped with
    chatalloc                       BotAllocChatState, then `handle`
    chatfree <state>                BotFreeChatState
    chatfile <state> <file> <name>  BotLoadChatFile, then `load` and its status
    chatchat <state>                the state's chat as rows, or `chat -` when it has none
    chatgender <state> <gender>     BotSetChatGender
    chatname <state> <name> <client>    BotSetChatName
    chatqueue <state> <type> <text> BotQueueConsoleMessage
    chatremove <state> <handle>     BotRemoveConsoleMessage
    chatnext <state>                BotNextConsoleMessage into a cleared structure, then `next`
    chatcount <state>               BotNumConsoleMessages, then `count`
    chatmatch <context> <text>      BotFindMatch, then `match` and a `variable` row for each variable
    chatvariable <variable> <size>  BotMatchVariable of the last match into a buffer of `size` bytes of '#'
    chatsyn <context> <text>        BotReplaceSynonyms in a 1024-byte buffer, then `text`
    chatunify <text>                UnifyWhiteSpaces, then `text`
    chatcontains <case> <text> <part>   StringContains, then `contains`
    chatinitial <state> <type> <context> <var>x8    BotInitialChat, then `message`; a `-` variable is NULL
    chatnum <state> <type>          BotNumInitialChats, then `count`
    chatreply <state> <message> <context> <vcontext> <var>x8
                                    BotReplyChat, then `reply` and `message`
    chatlength <state>              BotChatLength, then `length`
    chatenter <state> <client> <sendto>  BotEnterChat; the command it runs is a `command` row
    chatget <state> <size>          BotGetChatMessage into a buffer of `size` bytes of '#', then `text`

`chatinitial` and `chatnum` on a valid state that has no chat write `nochat` and call nothing: id's code reads the
chat through a null pointer there (the port answers 0 and builds no line; DIFFERENCES.md).

A `message` row is the state's line as it is, tildes and escapes included, or `-` for a state that isn't valid. The
library's rand is `botrandom`'s. A float is written as its bits in hexadecimal.
*/
#include "capture.h"
#include "bots.h"
#include "botlib/l_libvar.h"
#include "botlib/aasfile.h"
#include "game/be_aas.h"
#include "botlib/be_aas_def.h"
#include "game/be_ai_chat.h"

/* The world of the AAS, whose time the chat code reads (AAS_Time). */
extern aas_t aasworld;
extern int bot_developer;

/* be_ai_chat.c's own structures, which no header names (copied from that file). */
#define MAX_CHATTYPE_NAME 32
#define MT_VARIABLE 1
#define MT_STRING 2

typedef struct bot_chatmessage_s {
	char *chatmessage;
	float time;
	struct bot_chatmessage_s *next;
} bot_chatmessage_t;

typedef struct bot_chattype_s {
	char name[MAX_CHATTYPE_NAME];
	int numchatmessages;
	bot_chatmessage_t *firstchatmessage;
	struct bot_chattype_s *next;
} bot_chattype_t;

typedef struct bot_chat_s {
	bot_chattype_t *types;
} bot_chat_t;

typedef struct bot_randomstring_s {
	char *string;
	struct bot_randomstring_s *next;
} bot_randomstring_t;

typedef struct bot_randomlist_s {
	char *string;
	int numstrings;
	bot_randomstring_t *firstrandomstring;
	struct bot_randomlist_s *next;
} bot_randomlist_t;

typedef struct bot_synonym_s {
	char *string;
	float weight;
	struct bot_synonym_s *next;
} bot_synonym_t;

typedef struct bot_synonymlist_s {
	unsigned long int context;
	float totalweight;
	bot_synonym_t *firstsynonym;
	struct bot_synonymlist_s *next;
} bot_synonymlist_t;

typedef struct bot_matchstring_s {
	char *string;
	struct bot_matchstring_s *next;
} bot_matchstring_t;

typedef struct bot_matchpiece_s {
	int type;
	bot_matchstring_t *firststring;
	int variable;
	struct bot_matchpiece_s *next;
} bot_matchpiece_t;

typedef struct bot_matchtemplate_s {
	unsigned long int context;
	int type;
	int subtype;
	bot_matchpiece_t *first;
	struct bot_matchtemplate_s *next;
} bot_matchtemplate_t;

typedef struct bot_replychatkey_s {
	int flags;
	char *string;
	bot_matchpiece_t *match;
	struct bot_replychatkey_s *next;
} bot_replychatkey_t;

typedef struct bot_replychat_s {
	bot_replychatkey_t *keys;
	float priority;
	int numchatmessages;
	bot_chatmessage_t *firstchatmessage;
	struct bot_replychat_s *next;
} bot_replychat_t;

typedef struct bot_chatstate_s {
	int gender;
	int client;
	char name[32];
	char chatmessage[MAX_MESSAGE_SIZE];
	int handle;
	bot_consolemessage_t *firstmessage;
	bot_consolemessage_t *lastmessage;
	int numconsolemessages;
	bot_chat_t *chat;
} bot_chatstate_t;

/* be_ai_chat.c's globals, which no header names. */
extern bot_chatstate_t *botchatstates[MAX_CLIENTS + 1];
extern bot_matchtemplate_t *matchtemplates;
extern bot_synonymlist_t *synonyms;
extern bot_randomlist_t *randomstrings;
extern bot_replychat_t *replychats;

/* The match of the last `chatmatch`, which `chatvariable` reads. */
static bot_match_t lastMatch;

static void BeginRow( const char *label ) {
	FlushPrints();
	fputs( label, trace );
}

static void Field( const char *text ) {
	fputc( '\t', trace );
	WriteEscaped( text );
}

static void Number( int value ) {
	fprintf( trace, "\t%d", value );
}

static void Bits( float value ) {
	fprintf( trace, "\t%08x", *(unsigned *)&value );
}

static void EndRow( void ) {
	fputc( '\n', trace );
}

static void NumberRow( const char *label, int value ) {
	BeginRow( label );
	Number( value );
	EndRow();
}

static void TextRow( const char *label, const char *text ) {
	BeginRow( label );
	Field( text );
	EndRow();
}

/* A match template's or a key's pieces: `piece variable <n>`, or `piece string` and the strings. */
static void WritePieces( const bot_matchpiece_t *piece ) {
	const bot_matchstring_t *string;

	for ( ; piece; piece = piece->next ) {
		BeginRow( "piece" );
		if ( piece->type == MT_VARIABLE ) {
			Field( "variable" );
			Number( piece->variable );
		} else {
			Field( "string" );
			for ( string = piece->firststring; string; string = string->next ) {
				Field( string->string );
			}
		}
		EndRow();
	}
}

/* Lines in list order: `line`, the time's bits and the text. */
static void WriteLines( const bot_chatmessage_t *line ) {
	for ( ; line; line = line->next ) {
		BeginRow( "line" );
		Bits( line->time );
		Field( line->chatmessage );
		EndRow();
	}
}

static void Dump( void ) {
	const bot_synonymlist_t *list;
	const bot_synonym_t *synonym;
	const bot_randomlist_t *random;
	const bot_randomstring_t *string;
	const bot_matchtemplate_t *template;
	const bot_replychat_t *reply;
	const bot_replychatkey_t *key;

	for ( list = synonyms; list; list = list->next ) {
		BeginRow( "synonyms" );
		fprintf( trace, "\t%lu", list->context );
		Bits( list->totalweight );
		EndRow();
		for ( synonym = list->firstsynonym; synonym; synonym = synonym->next ) {
			BeginRow( "synonym" );
			Bits( synonym->weight );
			Field( synonym->string );
			EndRow();
		}
	}
	for ( random = randomstrings; random; random = random->next ) {
		BeginRow( "random" );
		Field( random->string );
		Number( random->numstrings );
		EndRow();
		for ( string = random->firstrandomstring; string; string = string->next ) {
			TextRow( "string", string->string );
		}
	}
	for ( template = matchtemplates; template; template = template->next ) {
		BeginRow( "template" );
		fprintf( trace, "\t%lu", template->context );
		Number( template->type );
		Number( template->subtype );
		EndRow();
		WritePieces( template->first );
	}
	for ( reply = replychats; reply; reply = reply->next ) {
		BeginRow( "reply" );
		Bits( reply->priority );
		Number( reply->numchatmessages );
		EndRow();
		for ( key = reply->keys; key; key = key->next ) {
			BeginRow( "key" );
			Number( key->flags );
			Field( key->string ? key->string : "-" );
			EndRow();
			WritePieces( key->match );
		}
		WriteLines( reply->firstchatmessage );
	}
}

static bot_chatstate_t *State( const char *handle ) {
	int number = atoi( handle );

	return number > 0 && number <= MAX_CLIENTS ? botchatstates[number] : NULL;
}

/* The state's line as it is, or `-` without a state. */
static void WriteMessage( const char *handle ) {
	bot_chatstate_t *state = State( handle );

	TextRow( "message", state ? state->chatmessage : "-" );
}

static void WriteChat( const char *handle ) {
	bot_chatstate_t *state = State( handle );
	const bot_chattype_t *type;

	if ( !state || !state->chat ) {
		TextRow( "chat", "-" );
		return;
	}
	for ( type = state->chat->types; type; type = type->next ) {
		BeginRow( "type" );
		Field( type->name );
		Number( type->numchatmessages );
		EndRow();
		WriteLines( type->firstchatmessage );
	}
}

static char *Variable( char *field ) { return strcmp( field, "-" ) ? field : NULL; }

/* A buffer of 1024 bytes of '#' with a zero at its end, which a verb fills and writes up to its first zero. */
static void ClearBuffer( char *buffer ) {
	memset( buffer, '#', 1023 );
	buffer[1023] = '\0';
}

static void WriteMatch( int found ) {
	char text[1024];
	int index;

	BeginRow( "match" );
	Number( found );
	Number( lastMatch.type );
	Number( lastMatch.subtype );
	Field( lastMatch.string );
	EndRow();
	for ( index = 0; index < MAX_MATCHVARIABLES; index++ ) {
		BotMatchVariable( &lastMatch, index, text, sizeof( text ) );
		BeginRow( "variable" );
		Number( lastMatch.variables[index].offset );
		Number( lastMatch.variables[index].length );
		Field( text );
		EndRow();
	}
}

static int RunConsoleVerb( char **field ) {
	bot_consolemessage_t message;
	int handle;

	if ( !strcmp( field[0], "chatqueue" ) ) {
		BotQueueConsoleMessage( atoi( field[1] ), atoi( field[2] ), field[3] );
	} else if ( !strcmp( field[0], "chatremove" ) ) {
		BotRemoveConsoleMessage( atoi( field[1] ), atoi( field[2] ) );
	} else if ( !strcmp( field[0], "chatnext" ) ) {
		memset( &message, 0, sizeof( message ) );
		handle = BotNextConsoleMessage( atoi( field[1] ), &message );
		BeginRow( "next" );
		Number( handle );
		Number( message.handle );
		Bits( message.time );
		Number( message.type );
		Field( message.message );
		EndRow();
	} else if ( !strcmp( field[0], "chatcount" ) ) {
		NumberRow( "count", BotNumConsoleMessages( atoi( field[1] ) ) );
	} else {
		return 0;
	}
	return 1;
}

static int RunTextVerb( char **field ) {
	char buffer[1024];

	if ( !strcmp( field[0], "chatmatch" ) ) {
		memset( &lastMatch, 0, sizeof( lastMatch ) );
		WriteMatch( BotFindMatch( field[2], &lastMatch, strtoul( field[1], NULL, 10 ) ) );
	} else if ( !strcmp( field[0], "chatvariable" ) ) {
		ClearBuffer( buffer );
		BotMatchVariable( &lastMatch, atoi( field[1] ), buffer, atoi( field[2] ) );
		TextRow( "text", buffer );
	} else if ( !strcmp( field[0], "chatsyn" ) ) {
		memset( buffer, 0, sizeof( buffer ) );
		Q_strncpyz( buffer, field[2], sizeof( buffer ) );
		BotReplaceSynonyms( buffer, strtoul( field[1], NULL, 10 ) );
		TextRow( "text", buffer );
	} else if ( !strcmp( field[0], "chatunify" ) ) {
		memset( buffer, 0, sizeof( buffer ) );
		Q_strncpyz( buffer, field[1], sizeof( buffer ) );
		UnifyWhiteSpaces( buffer );
		TextRow( "text", buffer );
	} else if ( !strcmp( field[0], "chatcontains" ) ) {
		NumberRow( "contains", StringContains( field[2], field[3], atoi( field[1] ) ) );
	} else {
		return 0;
	}
	return 1;
}

/* A valid state without a chat, whose initial chats id's code reads through a null pointer: `nochat` instead. */
static int WithoutChat( char **field ) {
	bot_chatstate_t *state;

	if ( strcmp( field[0], "chatinitial" ) && strcmp( field[0], "chatnum" ) ) {
		return 0;
	}
	state = State( field[1] );
	if ( !state || state->chat ) {
		return 0;
	}
	TextRow( "nochat", field[1] );
	return 1;
}

static int RunLineVerb( char **field ) {
	char buffer[1024];

	if ( WithoutChat( field ) ) {
		return 1;
	}
	if ( !strcmp( field[0], "chatinitial" ) ) {
		BotInitialChat( atoi( field[1] ), field[2], atoi( field[3] ), Variable( field[4] ), Variable( field[5] ),
			Variable( field[6] ), Variable( field[7] ), Variable( field[8] ), Variable( field[9] ),
			Variable( field[10] ), Variable( field[11] ) );
		WriteMessage( field[1] );
	} else if ( !strcmp( field[0], "chatnum" ) ) {
		NumberRow( "count", BotNumInitialChats( atoi( field[1] ), field[2] ) );
	} else if ( !strcmp( field[0], "chatreply" ) ) {
		NumberRow( "reply", BotReplyChat( atoi( field[1] ), field[2], atoi( field[3] ), atoi( field[4] ),
			Variable( field[5] ), Variable( field[6] ), Variable( field[7] ), Variable( field[8] ),
			Variable( field[9] ), Variable( field[10] ), Variable( field[11] ), Variable( field[12] ) ) );
		WriteMessage( field[1] );
	} else if ( !strcmp( field[0], "chatlength" ) ) {
		NumberRow( "length", BotChatLength( atoi( field[1] ) ) );
	} else if ( !strcmp( field[0], "chatenter" ) ) {
		BotEnterChat( atoi( field[1] ), atoi( field[2] ), atoi( field[3] ) );
	} else if ( !strcmp( field[0], "chatget" ) ) {
		ClearBuffer( buffer );
		BotGetChatMessage( atoi( field[1] ), buffer, atoi( field[2] ) );
		TextRow( "text", buffer );
	} else {
		return 0;
	}
	return 1;
}

int RunBotChatStep( int count, char **field ) {
	if ( strncmp( field[0], "chat", 4 ) ) {
		return 0;
	}
	if ( !botExport ) {
		SetUpBotImports();
	}
	if ( !strcmp( field[0], "chatsetup" ) ) {
		NumberRow( "setup", BotSetupChatAI() );
	} else if ( !strcmp( field[0], "chatshutdown" ) ) {
		BotShutdownChatAI();
	} else if ( !strcmp( field[0], "chatdump" ) ) {
		Dump();
	} else if ( !strcmp( field[0], "chatdeveloper" ) ) {
		bot_developer = atoi( field[1] );
	} else if ( !strcmp( field[0], "chattime" ) ) {
		aasworld.time = (float)atof( field[1] );
	} else if ( !strcmp( field[0], "chatalloc" ) ) {
		NumberRow( "handle", BotAllocChatState() );
	} else if ( !strcmp( field[0], "chatfree" ) ) {
		BotFreeChatState( atoi( field[1] ) );
	} else if ( !strcmp( field[0], "chatfile" ) ) {
		NumberRow( "load", BotLoadChatFile( atoi( field[1] ), field[2], field[3] ) );
	} else if ( !strcmp( field[0], "chatchat" ) ) {
		WriteChat( field[1] );
	} else if ( !strcmp( field[0], "chatgender" ) ) {
		BotSetChatGender( atoi( field[1] ), atoi( field[2] ) );
	} else if ( !strcmp( field[0], "chatname" ) ) {
		BotSetChatName( atoi( field[1] ), field[2], atoi( field[3] ) );
	} else {
		return RunConsoleVerb( field ) || RunTextVerb( field ) || RunLineVerb( field );
	}
	return 1;
}
