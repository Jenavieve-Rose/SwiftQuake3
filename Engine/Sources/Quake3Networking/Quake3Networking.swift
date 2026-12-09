// SPDX-License-Identifier: GPL-2.0-or-later
//
// Quake3Networking
//
// Everything on the wire: the Huffman coder, bit-level messages, delta codecs for entities, players and user commands, the fragmenting net channel, and the UDP and loopback transports.
//
// Ported from: qcommon/msg.c, huffman.c, net_chan.c, client/cl_net_chan.c, server/sv_net_chan.c
// First code lands in design-doc Phase 6. Until then this file only reserves the module, so that
// Package.swift fixes the dependency layering (design doc, section 6) from the first commit.
