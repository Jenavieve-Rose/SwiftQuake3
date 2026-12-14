/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: capture-script verbs for id's virtual machine (vm.c, vm_interpreted.c).

virtualmachine.py makes the programs. VM_Call passes the address of its first argument as the whole list, which only
works where arguments are on the stack, so the verbs call VM_CallInterpreted as it would.
*/
#include "capture.h"
#include "qcommon/vm_local.h"

static vm_t *machine;
static int errorCall = -1, calls;
static unsigned callChecksum;

/* The files under test allocate here (idcapture.py): id's own hunk keeps addresses in an int. */
void *Sq3_HunkAlloc( int size, ha_pref preference ) {
	return calloc( 1, size );
}

/* A float to an int as x86 does it: what doesn't fit becomes the lowest number. */
int Sq3_Truncate( float value ) {
	return value >= -2147483648.0f && value < 2147483648.0f ? (int)value : (int)0x80000000;
}

static unsigned Checksum( unsigned sum, const void *data, int size ) {
	const byte *next = data;
	int bit;

	for ( sum = ~sum; size > 0; size-- ) {
		sum ^= *next++;
		for ( bit = 0; bit < 8; bit++ ) {
			sum = ( sum >> 1 ) ^ ( sum & 1 ? 0xedb88320u : 0 );
		}
	}
	return ~sum;
}

static int Call( int command, int first, int second ) {
	int arguments[10] = { command, first, second };

	currentVM = machine;
	return VM_CallInterpreted( machine, arguments );
}

/* The host of the made-up programs. */
static int SystemCall( int *arguments ) {
	switch ( arguments[0] ) {
	case 1:
		*(int *)VM_ArgPtr( arguments[1] ) = arguments[2];
		return arguments[3];
	case 2:
		return Call( arguments[1], arguments[2], arguments[3] );
	default:
		return (int)( (unsigned)arguments[1] * 31u + (unsigned)arguments[2] );
	}
}

/* The host of a retail module: it does nothing, and keeps a checksum of what it was asked. */
static int RetailSystemCall( int *arguments ) {
	if ( arguments[0] == errorCall ) {
		Com_Error( ERR_DROP, "%s", (char *)VM_ArgPtr( arguments[1] ) );
	}
	calls++;
	callChecksum = Checksum( callChecksum, arguments, 20 );
	return 0;
}

static void WriteImage( void ) {
	fprintf( trace, "image\t%d\t%08x\n", machine->dataMask + 1, Checksum( 0, machine->dataBase, machine->dataMask + 1 ) );
}

static void RunOperation( int kind, int values ) {
	unsigned sum = 0;
	int first, second, result;

	for ( first = 0; first < values; first++ ) {
		for ( second = 0; second < values; second++ ) {
			result = Call( kind, first, second );
			sum = Checksum( sum, &result, 4 );
		}
	}
	fprintf( trace, "results\t%08x\n", sum );
}

static void RunSequences( int first, int count ) {
	int index;

	for ( index = first; index < first + count; index++ ) {
		fprintf( trace, "%08x\n", (unsigned)Call( index, index * 7919, *(int *)VM_ArgPtr( 4 ) ) );
	}
}

int RunVirtualMachineStep( int count, char **field ) {
	if ( !strcmp( field[0], "vmload" ) || !strcmp( field[0], "vmretail" ) ) {
		/* A module's name, and for a retail one the number of its call that reports an error. */
		com_developer = Cvar_Get( "developer", "0", CVAR_TEMP );
		VM_Clear();
		calls = 0;
		callChecksum = 0;
		errorCall = atoi( field[2] );
		machine = VM_Create( field[1], field[0][2] == 'l' ? SystemCall : RetailSystemCall, VMI_BYTECODE );
		currentVM = machine;
	} else if ( !strcmp( field[0], "vmrestart" ) ) {
		machine = VM_Restart( machine );
	} else if ( !strcmp( field[0], "vminfo" ) ) {
		VM_VmInfo_f();
	} else if ( !strcmp( field[0], "vmcall" ) ) {
		int result;

		/* id's program stack stays where an error left it. */
		machine->programStack = machine->dataMask + 1;
		result = Call( atoi( field[1] ), atoi( field[2] ), atoi( field[3] ) );

		FlushPrints();
		fprintf( trace, "result\t%d\t%d\t%08x\n", result, calls, callChecksum );
	} else if ( !strcmp( field[0], "operations" ) ) {
		RunOperation( atoi( field[1] ), atoi( field[2] ) );
	} else if ( !strcmp( field[0], "sequences" ) ) {
		RunSequences( atoi( field[1] ), atoi( field[2] ) );
	} else if ( !strcmp( field[0], "image" ) ) {
		WriteImage();
	} else {
		return 0;
	}
	return 1;
}
