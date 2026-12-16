// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/cl_cin.c` (`RoQInterrupt`, `readQuadInfo`,
// `setupQuad`, `recurseQuad`, `RoQPrepMcomp`).
extension RoQDecoder {
    /// The largest chunk id reads: a bigger size ends the film.
    static let largestChunk = 65_536

    /// Reads and decodes the next chunk, then the header of the one after it (`RoQInterrupt`).
    ///
    /// The chunk's data and the next header are read in one go. A frame draws into one of the two frames and
    /// marks the decoder dirty; a codebook fills the cells; sound becomes a ``RoQEvent/samples(_:)`` event unless the
    /// film is silent; a packet's chunks are all decoded from the bytes read. At the end of the file the film loops,
    /// holds or ends, as its flags say; an unknown chunk, or a header with id's file identifier or a size over
    /// 65,536, ends it.
    ///
    /// ```swift
    /// while decoder.status == .play, decoder.frameCount != wanted {
    ///     handle(decoder.interrupt(in: &workspace))
    /// }
    /// ```
    ///
    /// - Parameter workspace: The memory the films share.
    /// - Returns: What the client must do, in order.
    public mutating func interrupt(in workspace: inout RoQWorkspace) -> [RoQEvent] {
        var events: [RoQEvent] = []
        read(chunkSize + 8, into: &workspace)
        if played >= size {
            finish(in: &workspace, events: &events)
            return events
        }
        var data = 0
        while true {
            decodeChunk(at: data, in: &workspace, events: &events)
            if played >= size {
                finish(in: &workspace, events: &events)
                return events
            }
            data += chunkSize
            chunkIdentifier = workspace.short(data)
            chunkSize = workspace.short(data + 2) | Int(workspace.byte(data + 4)) << 16
            chunkArgument = workspace.short(data + 6)
            motionX = Int(Int8(bitPattern: workspace.byte(data + 7)))
            motionY = Int(Int8(bitPattern: workspace.byte(data + 6)))
            if chunkSize > Self.largestChunk || chunkIdentifier == Int(RoQChunkKind.signature) {
                status = .endOfFile
                if isLooping { events += restart(in: &workspace) }
                return events
            }
            guard packetRemaining != 0, status != .endOfFile else { break }
            packetRemaining -= 1
            data += 8
        }
        played += chunkSize + 8
        return events
    }

    /// Ends, holds or loops the film at the end of its file.
    ///
    /// - Parameters:
    ///   - workspace: The memory the films share.
    ///   - events: The events so far, which a loop adds to.
    private mutating func finish(in workspace: inout RoQWorkspace, events: inout [RoQEvent]) {
        if holdsAtEnd {
            status = .idle
        } else if isLooping {
            events += restart(in: &workspace)
        } else {
            status = .endOfFile
        }
    }

    /// Decodes the chunk whose data starts at `data` in the workspace's buffer (the switch of `RoQInterrupt`).
    ///
    /// - Parameters:
    ///   - data: The offset of the chunk's data in the buffer.
    ///   - workspace: The memory the films share.
    ///   - events: The events so far.
    private mutating func decodeChunk(at data: Int, in workspace: inout RoQWorkspace, events: inout [RoQEvent]) {
        guard let kind = RoQChunkKind(rawValue: UInt16(truncatingIfNeeded: chunkIdentifier)) else {
            status = .endOfFile
            return
        }
        switch kind {
        case .quadVQ:
            let isSecond = frameCount & 1 != 0
            otherFrameOffset = isSecond ? otherFrameOffsets.second : otherFrameOffsets.first
            prepareMotion(in: &workspace)
            workspace.drawCodes(at: data, second: isSecond, lineBytes: lineBytes)
            frameOffset = isSecond ? frameBytes / 4 : 0
            if frameCount == 0 {
                // The first frame is copied to the second, which the next frame is built from.
                let words = lineBytes * pictureSize.height / 4
                for index in 0..<max(0, words) where frameBytes / 4 + index < workspace.pixels.count {
                    workspace.pixels[frameBytes / 4 + index] = workspace.pixel(index)
                }
            }
            frameCount += 1
            isDirty = true
        case .codebook:
            workspace.decodeCodebook(at: data, flags: UInt16(truncatingIfNeeded: chunkArgument))
        case .soundMono:
            guard !isSilent else { break }
            let steps = (0..<chunkSize).map { workspace.byte(data + $0) }
            let samples = RoQAudio.monoToStereo(
                steps, flags: UInt16(truncatingIfNeeded: chunkArgument), square: workspace.square)
            events.append(
                .samples(
                    RoQSamples(
                        count: Int32(chunkSize), channels: 1, data: RoQAudio.bytes(of: samples, count: chunkSize))))
        case .soundStereo:
            guard !isSilent else { break }
            if frameCount == -1 { events.append(.soundRestarted) }
            let steps = (0..<(chunkSize + 1) & ~1).map { workspace.byte(data + $0) }
            let samples = RoQAudio.stereoToStereo(
                steps, size: chunkSize, flags: UInt16(truncatingIfNeeded: chunkArgument), square: workspace.square)
            let count = chunkSize >> 1
            events.append(
                .samples(
                    RoQSamples(count: Int32(count), channels: 2, data: RoQAudio.bytes(of: samples, count: count * 2))))
        case .quadInformation:
            if frameCount == -1 {
                readQuadInformation(at: data, in: workspace)
                layOutCells(in: &workspace)
                events.append(.clockStarted)
            }
            if frameCount != 1 { frameCount = 0 }
        case .packet:
            packetRemaining = chunkArgument
            chunkSize = 0
        case .quadHang:
            chunkSize = 0
        case .quadJPEG:
            break
        }
    }

    /// Reads the frame's size from a quad information chunk and sets the frames up for it (`readQuadInfo`).
    ///
    /// - Parameters:
    ///   - data: The offset of the chunk's data.
    ///   - workspace: The memory the films share.
    private mutating func readQuadInformation(at data: Int, in workspace: RoQWorkspace) {
        pictureSize = (workspace.short(data), workspace.short(data + 2))
        blockSizes = (workspace.short(data + 4), workspace.short(data + 6))
        frameHeight = pictureSize.height
        frameWidth = pictureSize.width
        lineBytes = frameWidth * 4
        frameBytes = frameHeight * lineBytes
        otherFrameOffsets = (frameBytes, -frameBytes)
        drawSize = (frameWidth, frameHeight)
    }

    /// Lays out the places of the cells in both frames, unless they are laid out for this size already
    /// (`setupQuad` with no offset).
    ///
    /// Each 16×16 block has four 8×8 cells, each followed by its four 4×4 cells, in rows from the top left. The
    /// list ends with 64 empty places. Lists too long for id's table, which only damaged films make, stop there.
    ///
    /// - Parameter workspace: The memory the films share.
    private mutating func layOutCells(in workspace: inout RoQWorkspace) {
        let (width, height) = pictureSize
        guard workspace.layout != (0, 0, width, height) else { return }
        workspace.layout = (0, 0, width, height)
        // id's unsigned product of the two sizes, then its counts.
        var cellTotal = Int(UInt32(truncatingIfNeeded: width * height)) / 16
        cellTotal += cellTotal / 4 + 64
        cellCount = 0
        var y = 0
        while y < height, cellCount < RoQWorkspace.cellCapacity {
            var x = 0
            while x < width, cellCount < RoQWorkspace.cellCapacity {
                addCells(x: x, y: y, size: 16, in: &workspace)
                x += 16
            }
            y += 16
        }
        let end = min(cellTotal, RoQWorkspace.cellCapacity)
        for index in min(max(0, cellTotal - 64), end)..<end {
            workspace.firstCells[index] = -1
            workspace.secondCells[index] = -1
        }
    }

    /// Adds the places of a block and of the blocks inside it down to 4×4, those of 8×8 or less that fit the frame
    /// (`recurseQuad`).
    ///
    /// - Parameters:
    ///   - x: The block's left in pixels.
    ///   - y: Its top in pixels.
    ///   - size: Its width and height: 16, 8 or 4.
    ///   - workspace: The memory the films share.
    private mutating func addCells(x: Int, y: Int, size: Int, in workspace: inout RoQWorkspace) {
        let right = min(pictureSize.width, frameWidth)
        let bottom = min(pictureSize.height, frameHeight)
        if x + size <= right, y + size <= bottom, size <= 8, cellCount < RoQWorkspace.cellCapacity {
            let offset = (y + ((frameHeight - bottom) >> 1)) * lineBytes + x * 4
            workspace.firstCells[cellCount] = Int32(truncatingIfNeeded: offset / 4)
            workspace.secondCells[cellCount] = Int32(truncatingIfNeeded: (offset + frameBytes) / 4)
            cellCount += 1
        }
        guard size != 4 else { return }
        let half = size >> 1
        addCells(x: x, y: y, size: half, in: &workspace)
        addCells(x: x + half, y: y, size: half, in: &workspace)
        addCells(x: x, y: y + half, size: half, in: &workspace)
        addCells(x: x + half, y: y + half, size: half, in: &workspace)
    }

    /// Fills the motion table for a frame: for each of the 256 codes, the byte offset from a cell to the block of
    /// the other frame it moves (`RoQPrepMcomp`).
    ///
    /// A code is 16 × horizontal step + vertical step, each 0…15 and centred on 8, added to the frame's mean
    /// motion. A frame four times as wide as it is high moves in steps of two.
    ///
    /// - Parameter workspace: The memory the films share.
    private mutating func prepareMotion(in workspace: inout RoQWorkspace) {
        var rowStep = lineBytes
        var columnStep = 4
        if pictureSize.width == pictureSize.height * 4 {
            rowStep *= 2
            columnStep *= 2
        }
        for y in 0..<16 {
            let rowOffset = (y + motionY - 8) * rowStep
            for x in 0..<16 {
                let columnOffset = (x + motionX - 8) * columnStep
                workspace.motion[x * 16 + y] = Int32(truncatingIfNeeded: otherFrameOffset - (rowOffset + columnOffset))
            }
        }
    }
}
