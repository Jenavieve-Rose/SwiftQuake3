/* SPDX-License-Identifier: GPL-2.0-or-later */
/*
SwiftQuake3 comparison harness: what the two files of network verbs share.
*/
#ifndef SQ3_ID_NETWORK_H
#define SQ3_ID_NETWORK_H

#define MAX_DATAGRAMS 1024

typedef struct {
	byte data[MAX_MSGLEN * 2];
	int length;
} datagram_t;

/* Every datagram sent since the start, and how many of them are in the trace already. */
extern datagram_t datagrams[MAX_DATAGRAMS];
extern int datagramCount, datagramsWritten;

/* The CRC-32 of some bytes. */
unsigned Checksum( const byte *data, int size );

void WriteHexadecimal( const byte *data, int size );
int ReadHexadecimal( const char *text, byte *data );

/* Fills a message's body with bytes that depend on their place and a seed. */
void FillPattern( byte *data, int size, int seed );

/* The address of the made-up server (0) or client (1). */
netadr_t NetworkAddress( int isClient );

/* Netchan_Init with a port identifier that can be another than the last. */
void StartPort( int port );

/* The verbs of network_connection.c. */
int RunConnectionStep( int count, char **field );

#endif
