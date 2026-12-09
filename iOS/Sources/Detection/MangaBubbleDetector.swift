//
//  Copyright © 2026 izual. All rights reserved.
//

import CoreGraphics
import Foundation

// MARK: - MangaBubbleDetector

/// Isolates white dialogue bubbles so each can be passed to the user's OCR service.
struct MangaBubbleDetector {
    // MARK: Internal

    /// Line boxes stacked into columns: groups offset side by side or staggered, or stacked apart with
    /// a neck between them (strips given), or nothing.
    static func lineSeeds(_ rows: [CGRect], strips: [CGRect] = []) -> [[CGRect]] {
        let area = { (rect: CGRect) in rect.isNull ? 0 : rect.width * rect.height }
        var parent = Array(rows.indices)
        func root(_ index: Int) -> Int {
            var index = index
            while parent[index] != index { index = parent[index] }
            return index
        }
        let pitch = linePitch(rows)
        for lhs in rows.indices {
            for rhs in rows.indices where rhs > lhs && bridges(rows[lhs], rows[rhs], pitch: pitch) {
                parent[root(lhs)] = root(rhs)
            }
        }
        // In the order of their first line: a dictionary's order changes from launch to launch, and the
        // merges below take the first pair that fits.
        var groups = Dictionary(grouping: rows.indices, by: root).values
            .sorted { $0[0] < $1[0] }
            .map { $0.map { rows[$0] } }
        // Groups sharing a column belong together even across a gap (a skipped or missed line), unless
        // they are stacked apart.
        func apart(_ lhs: [CGRect], _ rhs: [CGRect], _ lhsBox: CGRect, _ rhsBox: CGRect) -> Bool {
            let distance = lhs.flatMap { top in rhs.map { abs($0.midY - top.midY) } }.min() ?? 0
            return stackedApart(lhsBox, rhsBox, strips: strips, pitch: pitch, distance: distance)
        }
        var merged = true
        while merged {
            merged = false
            let boxes = groups.map { $0.reduce(CGRect.null) { $0.union($1) } }
            search: for i in groups.indices {
                for j in groups.indices where j > i {
                    let across = min(boxes[i].maxX, boxes[j].maxX) - max(boxes[i].minX, boxes[j].minX)
                    // One column: overlapping and centred alike (line boxes are padded, so overlap
                    // alone misleads).
                    let narrow = min(boxes[i].width, boxes[j].width)
                    if across >= narrow * 0.4, abs(boxes[i].midX - boxes[j].midX) <= narrow * 0.3,
                       !apart(groups[i], groups[j], boxes[i], boxes[j]) {
                        groups[i] += groups[j]
                        groups.remove(at: j)
                        merged = true
                        break search
                    }
                }
            }
        }
        let total = rows.reduce(CGFloat.zero) { $0 + area($1) }
        let seeds = groups.filter { $0.reduce(CGFloat.zero) { $0 + area($1) } >= total * 0.12 }
        guard seeds.count >= 2 else { return [] }
        // A chain of balloons (two, three...) top to bottom: each next one offset from the one before
        // (or stacked apart with a neck between).
        let chain = seeds.sorted { ($0.map(\.minY).min() ?? 0) < ($1.map(\.minY).min() ?? 0) }
        let boxes = chain.map { $0.reduce(CGRect.null) { $0.union($1) } }
        for index in 1 ..< chain.count {
            let upper = boxes[index - 1], lower = boxes[index]
            let across = min(upper.maxX, lower.maxX) - max(upper.minX, lower.minX)
            // Offset: overlapping little, or centred apart (the groups are already more than a line apart).
            let narrow = min(upper.width, lower.width)
            let offset = across < narrow * 0.5 || abs(upper.midX - lower.midX) > narrow * 0.3
            guard offset || apart(chain[index - 1], chain[index], upper, lower) else { return [] }
        }
        return chain
    }

    func bubbles(
        in original: CGImage,
        model: BubblePop? = BubblePop.bundled,
        lines: [CGRect],
        splitConnected: Bool = false,
        pageLines scanned: [CGRect]? = nil
    ) throws
        -> [MangaTextRegion] {
        // The page's text lines from the line detector: given by the caller when it needs them too.
        let scanLines = { scanned ?? ((try? MangaTextDetector().textLines(in: original)) ?? []) }
        var bubbles: [MangaTextRegion] = []
        let width = CGFloat(original.width), height = CGFloat(original.height)
        let normalize = { (line: CGRect) in
            CGRect(x: line.minX / width, y: line.minY / height, width: line.width / width, height: line.height / height)
        }
        let normalizedLines = lines.map(normalize)
        if let mask = try? model?.mask(in: original) {
            let raster = try WhiteRegions(image: original, mask: mask)
            let blocks = splitConnected ? normalizedLines.map(raster.pixelRect) : []
            var refinedLines: [CGRect]?
            var pageLines: [CGRect]?
            bubbles = raster.regionIDs.flatMap { label -> [MangaTextRegion] in
                let strips = raster.interiorStrips(in: label)
                if splitConnected, !raster.hasInk(in: strips) { return [] }
                // The line detector's boxes: they bridge lines the block detector missed, seed the split
                // when it saw one block (or none) for two balloons, and give the pieces their lettering
                // masks.
                let blocksInside = boxesInside(strips: strips, boxes: blocks).count
                if refinedLines == nil, splitConnected {
                    let detected = scanLines().filter { $0.width >= 8 && $0.height >= 8 }
                    pageLines = detected
                    refinedLines = detected.map { raster.pixelRect(for: normalize($0)) }
                }
                var seeds = splitSeeds(strips: strips, around: blocks, lines: refinedLines ?? [])
                // Lettering half off the white is free text on a panel's plain ground, not a balloon's:
                // leave it to the captions outside balloons, whose crop takes the whole block.
                let size = { (rect: CGRect) in rect.isNull ? 0 : rect.width * rect.height }
                let inside = { (block: CGRect) in strips.reduce(CGFloat.zero) { $0 + size(block.intersection($1)) } }
                // (A line of it running off the white, not just the block: a block can take in a word
                // outside the balloon, "Eh?" by its outline.)
                if let block = blocks.max(by: { inside($0) < inside($1) }), size(block) > 0 {
                    let share = inside(block) / size(block)
                    let straddling = (refinedLines ?? []).contains { line in
                        guard size(line) > 0, !line.intersection(block).isNull else { return false }
                        let part = inside(line) / size(line)
                        return part >= 0.4 && part < 0.85
                    }
                    // (One text only: a block over two joined balloons takes in the gap between them.)
                    // (And every line of it starting on this white: a whole line off it is in a piece of the
                    // same balloon that the mask broke away.)
                    let detached = (refinedLines ?? []).contains { line in
                        size(line) > 0 && size(line.intersection(block)) >= size(line) * 0.5 && inside(line) <
                            size(line) * 0.1
                    }
                    // (A block mostly inside a bigger one is the same text: the detector can add one line's.)
                    let own = boxesInside(strips: strips, boxes: blocks)
                    let texts = own.filter { inner in
                        !own.contains { other in
                            other != inner && size(other) > size(inner) && size(other.intersection(inner)) >=
                                size(inner) * 0.8
                        }
                    }
                    if seeds.isEmpty, share >= 0.3, share < 0.8, straddling, texts.count <= 1, !detached { return [] }
                    // White halos round some letters of a caption outlined in white read as small balloons: a
                    // region with under a third of its text block, and white smaller than half of it, is no
                    // balloon (one holds its block, and is larger); the block is read as a caption.
                    let white = strips.reduce(CGFloat.zero) { $0 + size($1) }
                    if share < 0.3, white < size(block) * 0.5 { return [] }
                }
                var captionCut = false
                if seeds.isEmpty, blocksInside > 0, let pageLines {
                    // Two caption-like boxes overlapping like steps: their shared rows come back joined.
                    let box = strips.reduce(CGRect.null) { $0.union($1) }
                    let scaleX = width / raster.width, scaleY = height / raster.height
                    let imageBox = CGRect(
                        x: box.minX * scaleX, y: box.minY * scaleY, width: box.width * scaleX,
                        height: box.height * scaleY
                    )
                    if let pieces = CaptionSplitter.pieces(imageBox, lines: pageLines, in: original) {
                        seeds = pieces.map { $0.map { raster.pixelRect(for: normalize($0)) } }
                        captionCut = true
                    }
                }
                // Texts side by side whose rows came back joined: cut each group at the gutter between.
                if !captionCut {
                    let groups = seeds.isEmpty ? [boxesInside(strips: strips, boxes: refinedLines ?? [])] : seeds
                    let cut = groups.map { raster.splitAtGutter($0) }
                    if cut.contains(where: { $0 != nil }) {
                        seeds = zip(groups, cut).flatMap { group, halves in halves ?? [group] }
                        captionCut = true
                    }
                }
                let seeded = seededSplit(strips: strips, seeds: seeds, minShare: captionCut ? 0.04 : 0.12)
                let seededPieces = seeded.compactMap { group -> MangaTextRegion? in
                    guard let layout = raster.textArea(
                        in: label,
                        strips: group.strips,
                        clippedTo: group.part,
                        stripsOnly: true
                    )
                    else { return nil }
                    // Lettering: lines touching this piece's seeds, cut where the piece's own strips end on
                    // the line's rows, so a row joined across two captions gives each piece its half.
                    // After a caption cut the seeds are this piece's lines, already cut between the captions.
                    // Each row also gives the reach of the OCR crop: the line inside the piece, up to a
                    // letter past the strips, as lettering outlined in white can run onto dark ground.
                    let own = captionCut ? [] : (refinedLines ?? []).filter { line in
                        group.blocks.contains { !line.intersection($0).isNull }
                    }
                    let rowHeight = own.map(\.height).sorted().dropFirst(own.count / 2).first ?? 0
                    let lined = own.compactMap { full -> (mask: CGRect, reach: CGRect)? in
                        guard let line = Self.trim(full, toNeighboursOf: group.blocks, in: seeded.map(\.blocks))
                        else { return nil }
                        let core = group.strips.filter { $0.midY >= line.minY && $0.midY <= line.maxY }
                            .map { line.insetBy(dx: -4, dy: 0).integral.intersection($0) }.filter { !$0.isNull }
                        guard let left = core.map(\.minX).min(),
                              let right = core.map(\.maxX).max() else { return nil }
                        let box = CGRect(x: left, y: line.minY - 4, width: right - left, height: line.height + 8)
                            .intersection(group.part)
                        // Only onto dark ground: past the strips on a white side lies the neighbour's text.
                        let slack = line.width > line.height && line.height <= rowHeight * 1.6 ? line.height * 0.6 : 0
                        let dark = { (from: CGFloat, to: CGFloat) in
                            to - from >= 1 && raster.inkShare(CGRect(
                                x: from,
                                y: line.minY,
                                width: to - from,
                                height: line.height
                            )) >= 0.5
                        }
                        let lower = max(line.minX, box.minX - slack), upper = min(line.maxX, box.maxX + slack)
                        let from = dark(lower, box.minX) ? lower : box.minX,
                            to = dark(box.maxX, upper) ? upper : box.maxX
                        let reach = CGRect(x: from, y: box.minY, width: to - from, height: box.height)
                            .intersection(group.part).union(box)
                        return box.width >= 4 && box.height >= 4 ? (box, reach) : nil
                    }
                    let letters = captionCut ? group.blocks.map { $0.insetBy(dx: -4, dy: -4).intersection(group.part) }
                        .filter { $0.width >= 4 && $0.height >= 4 } : lined.map(\.mask)
                    // Lines the detector missed count after a cut too: a cut piece's own seeds are only the lines read.
                    let lettering = letters
                        // Blocks away from this piece's lettering are other texts (a sound effect by the balloon),
                        // with a little margin: the block detector's box can stop short of the glyphs.
                        + missedLines(
                            next: letters,
                            in: group,
                            raster: raster,
                            lines: (refinedLines ?? []) + blocks.filter { block in
                                !letters.contains { $0.intersects(block) }
                            }.map { $0.insetBy(dx: -4, dy: -4) }
                        )
                    let masks = lettering.isEmpty ? group.strips : lettering
                    // After a caption cut the OCR crop keeps only this piece's own lines: one rectangle
                    // around them reaches into the neighbour's joined row.
                    let ocrMasks = lettering.isEmpty ? group.strips
                        : captionCut ? lettering :
                        [(lettering + lined.map(\.reach)).reduce(CGRect.null) { $0.union($1) }]
                    return region(
                        in: original, area: raster.normalized(layout), masks: masks.map(raster.normalized),
                        ocrMasks: ocrMasks.map(raster.normalized), fallbackMasks: group.strips.map(raster.normalized),
                        usesPaperOverlay: true, limitsPaperToMasks: true
                    )
                }
                if !seededPieces.isEmpty, seededPieces.count == seeded.count { return seededPieces }
                let sides = splitBubble(strips: strips, around: blocks, lines: refinedLines ?? [])
                if !sides.isEmpty, refinedLines == nil {
                    let detected = scanLines()
                    refinedLines = detected.map { raster.pixelRect(for: normalize($0)) }
                }
                let pieces = sides.compactMap { part -> MangaTextRegion? in
                    let clipped = strips.map { $0.intersection(part) }.filter { !$0.isEmpty }
                    guard let layout = raster.textArea(in: label, strips: clipped, clippedTo: part) else { return nil }
                    let letters = lettering(in: part, blocks: blocks, lineBoxes: refinedLines ?? [])
                    let masks = letters.isEmpty ? clipped : letters
                    let ocrMasks = letters.isEmpty ? clipped : [letters.reduce(CGRect.null) { $0.union($1) }]
                    return region(
                        in: original, area: raster.normalized(layout), masks: masks.map(raster.normalized),
                        ocrMasks: ocrMasks.map(raster.normalized), fallbackMasks: clipped.map(raster.normalized),
                        usesPaperOverlay: true, limitsPaperToMasks: true
                    )
                }
                if !pieces.isEmpty, pieces.count == sides.count { return pieces }
                guard let area = raster.textArea(in: label, strips: strips),
                      let bubble = region(
                          in: original,
                          area: raster.normalized(area),
                          masks: strips.map(raster.normalized),
                          usesPaperOverlay: true
                      )
                else { return [] }
                return [bubble]
            }
        }
        // A text line can recover a small white bubble missed by the segmentation model.
        let outsideBubbles = normalizedLines.filter { line in
            !bubbles.contains { bubble in bubble.masks.contains { $0.intersects(line) } }
        }
        guard !outsideBubbles.isEmpty else { return bubbles.sorted { $0.textArea.midY < $1.textArea.midY } }
        let raster = try WhiteRegions(image: original)
        var groupedText: [Int32: [CGRect]] = [:]
        for line in outsideBubbles {
            let box = raster.pixelRect(for: line)
            guard box.width >= 4, box.height >= 4, let region = raster.region(around: box) else { continue }
            groupedText[region, default: []].append(box)
        }

        bubbles += groupedText.compactMap { label, letters in
            guard let area = raster.textArea(in: label) else { return nil }
            let masks = letters.compactMap { raster.mask(around: $0, in: label) }.map(raster.normalized)
            guard masks.count == letters.count else { return nil }
            // The translation's room stays near the lettering: the white around a caption box missed by
            // the segmentation can be a whole panel's ground, joining it to the balloons across the panel.
            let core = letters.reduce(CGRect.null) { $0.union($1) }
            let reach = max(core.width, core.height) * 0.5
            let room = area.intersection(core.insetBy(dx: -reach, dy: -reach))
            return region(in: original, area: raster.normalized(room.isNull ? area : room), masks: masks)
        }
        return bubbles.sorted { $0.textArea.midY < $1.textArea.midY }
    }

    // MARK: Private

    /// A line the detector joined across two pieces' text (a caption beside a balloon) is cut where the
    /// other piece's text begins on its rows, so neither piece reads the other's words.
    private static func trim(_ line: CGRect, toNeighboursOf own: [CGRect], in groups: [[CGRect]]) -> CGRect? {
        let size = { (rect: CGRect) in rect.isNull ? 0 : rect.width * rect.height }
        var left = line.minX, right = line.maxX
        // Which side a neighbour is on: against this piece's own boxes on the line, not the line's
        // middle, since a joined row can reach far past the neighbour.
        let anchor = own.filter { !$0.intersection(line).isNull }.reduce(CGRect.null) { $0.union($1) }
        let middle = anchor.isNull ? line.midX : anchor.midX
        for other in groups where other != own {
            for box in other where min(box.maxY, line.maxY) - max(box.minY, line.minY) > 0 {
                guard size(box.intersection(line)) < size(line) * 0.8 else { continue }
                if box.midX < middle { left = max(left, box.maxX) } else { right = min(right, box.minX) }
            }
        }
        return right - left >= 4 ? CGRect(x: left, y: line.minY, width: right - left, height: line.height) : nil
    }

    /// Line pitch: from each horizontal line to the next one below it in the same column (median).
    private static func linePitch(_ lines: [CGRect]) -> CGFloat? {
        let flat = lines.filter { $0.width > $0.height }
        let pitches = flat.compactMap { line -> CGFloat? in
            flat.filter { other in
                other.midY > line.midY + min(line.height, other.height) * 0.5
                    && min(line.maxX, other.maxX) - max(line.minX, other.minX) >= min(line.width, other.width) * 0.4
            }.map { $0.midY - line.midY }.min()
        }.sorted()
        return pitches.isEmpty ? nil : pitches[pitches.count / 2]
    }

    /// Two text groups stacked in one column are two balloons when they sit apart (not next lines)
    /// and the white region narrows between them: one tall balloon is widest mid-way.
    private static func stackedApart(
        _ first: CGRect, _ second: CGRect, strips: [CGRect], pitch: CGFloat?, distance: CGFloat
    )
        -> Bool {
        let (upper, lower) = first.minY <= second.minY ? (first, second) : (second, first)
        guard let pitch, distance > pitch * 1.8, !strips.isEmpty else { return false }
        func width(at row: CGFloat) -> CGFloat {
            strips.reduce(CGFloat.zero) { $0 + ($1.minY <= row && row < $1.maxY ? $1.width : 0) }
        }
        func widest(_ box: CGRect) -> CGFloat {
            stride(from: box.minY.rounded(.down), to: box.maxY, by: 1).map(width).max() ?? 0
        }
        let neck = stride(from: upper.maxY.rounded(.down), to: lower.minY, by: 1).map(width).min() ?? .infinity
        return neck < min(widest(upper), widest(lower)) * 0.8
    }

    private static func distance(_ line: CGRect, to seeds: [CGRect]) -> CGFloat {
        seeds.map { seed in
            hypot(
                max(0, seed.minX - line.midX, line.midX - seed.maxX),
                max(0, seed.minY - line.midY, line.midY - seed.maxY)
            )
        }.min() ?? .infinity
    }

    /// With the line pitch known, two horizontal lines link when their centres are under two pitches
    /// apart: line boxes carry detector padding, so edges mislead.
    private static func bridges(_ lhs: CGRect, _ rhs: CGRect, pitch: CGFloat? = nil) -> Bool {
        let across = min(lhs.maxX, rhs.maxX) - max(lhs.minX, rhs.minX)
        let along = min(lhs.maxY, rhs.maxY) - max(lhs.minY, rhs.minY)
        let tall = { (rect: CGRect) in rect.height >= rect.width * 1.5 }
        if !tall(lhs), !tall(rhs) {
            guard across >= min(lhs.width, rhs.width) * 0.4 else { return false }
            guard let pitch else { return -along <= min(lhs.height, rhs.height) }
            return abs(lhs.midY - rhs.midY) <= pitch * 1.8
        }
        return tall(lhs) && tall(rhs) && along >= min(lhs.height, rhs.height) * 0.4
            && -across <= min(lhs.width, rhs.width)
    }

    /// Rows of ink in the piece just above or below its lettering that no detected line covers: the
    /// line detector can miss a short line ("IDEA!", "THE JOB?"), which would then be cut from the
    /// OCR crop and left showing under the translation.
    private func missedLines(
        next letters: [CGRect], in group: (blocks: [CGRect], strips: [CGRect], part: CGRect), raster: WhiteRegions,
        lines: [CGRect]
    )
        -> [CGRect] {
        let size = { (rect: CGRect) in rect.isNull ? 0 : rect.width * rect.height }
        guard !letters.isEmpty else { return [] }
        let heights = letters.map(\.height).sorted()
        let lineHeight = heights[heights.count / 2]
        let text = letters.reduce(CGRect.null) { $0.union($1) }
        // Only a line's reach above and below: further ink (a neighbour's outline, speed lines) is not
        // this piece's lettering.
        let reach = text.insetBy(dx: -lineHeight * 0.5, dy: -lineHeight * 1.3)
        let near = group.strips.map { $0.intersection(reach) }.filter { !$0.isNull && !$0.isEmpty }
        // The rows each read line takes (its box carries 4 px of padding).
        let rows = letters.map { ($0.minY + 4, $0.maxY - 4) }
        return raster.inkBands(in: near).compactMap { band -> CGRect? in
            // A missed line stands apart from the lines read, past a gap of white rows (above, below or
            // between them: a small page loses lines in the middle too); ink running on into the
            // lettering (a burst balloon's rays, the outline) is not a line of its own.
            // A line of lettering sits in the text's column and is no wider than it by much; the rays
            // of a burst balloon or speed lines run the piece's whole width.
            guard !rows.contains(where: { min($0.1, band.maxY) - max($0.0, band.minY) > 0 }),
                  band.height >= lineHeight * 0.3,
                  band.width <= text.width * 1.5,
                  min(band.maxX, text.maxX) - max(band.minX, text.minX) >= band.width * 0.5,
                  // Ink on a detected line is someone's read lettering (a neighbour's, past the seam).
                  !lines.contains(where: { size($0.intersection(band)) >= min(size($0), size(band)) * 0.15 })
            else { return nil }
            return band.insetBy(dx: -4, dy: -4).intersection(group.part)
        }.filter { !$0.isNull }
    }

    private func region(
        in image: CGImage, area: CGRect, masks: [CGRect], ocrMasks: [CGRect]? = nil, fallbackMasks: [CGRect]? = nil,
        usesPaperOverlay: Bool = false, limitsPaperToMasks: Bool = false
    )
        -> MangaTextRegion? {
        guard let crop = textCrop(from: image, masks: ocrMasks ?? masks) else { return nil }
        let fallback = fallbackMasks.flatMap { textCrop(from: image, masks: $0) } ?? crop
        return MangaTextRegion(
            crop: MangaTextDetector().preparedOCRImage(crop), fallbackCrop: fallback,
            textArea: area, masks: masks, kind: .bubble,
            usesPaperOverlay: usesPaperOverlay, limitsPaperToMasks: limitsPaperToMasks
        )
    }

    private func lettering(in part: CGRect, blocks: [CGRect], lineBoxes: [CGRect]) -> [CGRect] {
        let ownsCenter = { (box: CGRect) in part.contains(CGPoint(x: box.midX, y: box.midY)) }
        let seeds = blocks.filter(ownsCenter)
        // A line can fall in a hole in the BubblePop mask. Keep it when it aligns with the
        // detected column even if its center is outside the model's white interior strips.
        let lines = lineBoxes.filter { line in
            ownsCenter(line) && seeds.contains { seed in
                let overlap = min(seed.maxX, line.maxX) - max(seed.minX, line.minX)
                return overlap >= min(seed.width, line.width) * 0.4
            }
        }
        return lines.map { $0.insetBy(dx: -4, dy: -4).integral.intersection(part) }
            .filter { !$0.isEmpty }
    }

    /// Seeds for splitting one white region, as groups of boxes (one group per balloon):
    /// - two or more comic-detector blocks: grouped by the column rules, line boxes bridging holes
    ///   the block detector left ("THIS KIND … …?");
    /// - one block (a whole page scanned at once often gives one block for neighbouring balloons):
    ///   the line boxes stacked into columns, kept only as two groups offset side by side or
    ///   staggered (stacked text is one balloon, or the straight cut's job).
    private func splitSeeds(strips: [CGRect], around blocks: [CGRect], lines: [CGRect]) -> [[CGRect]] {
        guard !strips.isEmpty else { return [] }
        let area = { (rect: CGRect) in rect.isNull ? 0 : rect.width * rect.height }
        var found = boxesInside(strips: strips, boxes: blocks)
        let extra = boxesInside(strips: strips, boxes: lines)
        // The line boxes alone, for when the blocks give one group: a box spanning two rows (the line
        // detector sometimes returns one) would glue the columns.
        func byLines() -> [[CGRect]] {
            guard extra.count >= 2 else { return [] }
            let all = extra.map(\.height).sorted()
            let rows = extra.filter { $0.height <= all[all.count / 2] * 1.6 }
            return rows.count >= 2 ? Self.lineSeeds(rows, strips: strips) : []
        }
        if found.count < 2 { return byLines() }
        // Lines of one balloon stack in a column, so horizontal blocks that overlap across and sit
        // within about a line (between their nearest text lines) stay together;
        // vertical blocks do the same side by side. Blocks that largely overlap stay together too.
        // Mere nearness does not count: on a whole page the text of two balloons can be a few pixels
        // apart, and two caption boxes of horizontal text standing side by side are not columns of one
        // balloon. Balloons stacked straight above each other are left to the straight cut.
        // Rows of text: a box over twice the usual height (the line detector can join a row with a
        // bracket or the next row) would throw the pitch and the distances off.
        let heights = extra.filter { $0.width > $0.height }.map(\.height).sorted()
        let rowLines = heights.isEmpty ? [] : extra.filter { $0.height <= heights[heights.count / 2] * 1.6 }
        let pitch = Self.linePitch(rowLines)
        func horizontal(_ box: CGRect) -> Bool {
            let hits = extra.filter { !$0.intersection(box).isNull }
            guard !hits.isEmpty else { return box.width >= box.height }
            return hits.filter { $0.width > $0.height }.count * 2 >= hits.count
        }
        func together(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
            if area(lhs.intersection(rhs)) >= min(area(lhs), area(rhs)) * 0.3 { return true }
            let across = min(lhs.maxX, rhs.maxX) - max(lhs.minX, rhs.minX)
            let along = min(lhs.maxY, rhs.maxY) - max(lhs.minY, rhs.minY)
            let flat = horizontal(lhs)
            guard flat == horizontal(rhs) else { return false }
            if flat {
                guard across >= min(lhs.width, rhs.width) * 0.4 else { return false }
                // The distance between the nearest lines of the two blocks, in line pitches: next lines
                // of one balloon are one pitch apart, a missed line makes two, and a block's own margin
                // varies.
                let upper = rowLines.filter { !$0.intersection(lhs).isNull }
                let lower = rowLines.filter { !$0.intersection(rhs).isNull }
                guard let pitch, !upper.isEmpty, !lower.isEmpty else {
                    return -along <= min(lhs.height, rhs.height) * 1.2
                }
                let distance = upper.flatMap { top in lower.map { abs($0.midY - top.midY) } }.min() ?? 0
                return distance <= pitch * 1.8
            }
            return along >= min(lhs.height, rhs.height) * 0.4 && -across <= min(lhs.width, rhs.width) * 1.5
        }
        // A whole-page scan can also return one block wrapping the text of two balloons beside the
        // blocks of each: a block covering two blocks that are not together is that wrapper.
        let wrappers = found.filter { outer in
            let covered = found.filter { inner in
                inner != outer && area(inner.intersection(outer)) >= area(inner) * 0.4 && area(outer) >= area(inner) *
                    1.5
            }
            return covered.indices.contains { i in covered.indices.contains { j in j > i && !together(
                covered[i],
                covered[j]
            ) } }
        }
        found.removeAll { wrappers.contains($0) }
        let inside = found + extra
        var parent = Array(inside.indices)
        func root(_ index: Int) -> Int {
            var index = index
            while parent[index] != index { index = parent[index] }
            return index
        }
        for lhs in found.indices {
            for rhs in found.indices where rhs > lhs && together(found[lhs], found[rhs]) {
                parent[root(lhs)] = root(rhs)
            }
        }
        // Bridging lines link only in the reading direction: a horizontal line to what is above or
        // below it, a vertical column to the columns beside it. A line overlapping the text of two
        // groups (the line detector can join a row across side-by-side balloons) is left out; one
        // sitting in the gap between them is exactly what bridges a hole.
        let blockRoots = found.indices.map(root)
        let usable = extra.map { line in
            Set(found.indices.filter { !line.intersection(found[$0]).isNull }.map { blockRoots[$0] }).count < 2
        }
        for (offset, line) in extra.enumerated() where usable[offset] {
            let node = found.count + offset
            // A line joins a block it overlaps; one in a gap reaches the block through the block's own
            // lines (by edges only when the block has none).
            for index in found.indices {
                let block = found[index]
                let own = extra.contains { !$0.intersection(block).isNull }
                if !line.intersection(block).isNull || (!own && Self.bridges(line, block)) {
                    parent[root(node)] = root(index)
                }
            }
            for (other, candidate) in extra.enumerated()
                where other != offset && usable[other] && Self.bridges(line, candidate, pitch: pitch) {
                parent[root(node)] = root(found.count + other)
            }
        }
        // Groups are seeded by detected blocks; a group of bridging lines alone does not count. One
        // group can still be two balloons when one block wraps both (beside a block of one of them).
        let roots = Array(Set(found.indices.map(root))).sorted()
        guard roots.count >= 2 else { return byLines() }
        return roots.map { group in
            inside.indices.filter { ($0 < found.count || usable[$0 - found.count]) && root($0) == group }
                .map { inside[$0] }
        }
    }

    /// Gives every interior pixel to the nearest seed group, so the boundary runs through the neck
    /// between joined balloons even where no straight cut separates their text.
    /// `minShare`: the least part of the interior each piece must own; a gutter cut (`captionCut`) has
    /// its text to vouch for it, and that text can sit mostly off the white region (a caption on the art).
    private func seededSplit(strips: [CGRect], seeds groups: [[CGRect]], minShare: CGFloat = 0.12)
        -> [(blocks: [CGRect], strips: [CGRect], part: CGRect)] {
        guard groups.count >= 2, !strips.isEmpty else { return [] }
        let area = { (rect: CGRect) in rect.isNull ? 0 : rect.width * rect.height }
        func distance(_ x: CGFloat, _ y: CGFloat, _ rect: CGRect) -> CGFloat {
            hypot(max(0, rect.minX - x, x - rect.maxX), max(0, rect.minY - y, y - rect.maxY))
        }
        func nearest(_ x: CGFloat, _ y: CGFloat) -> Int {
            groups.indices.min { lhs, rhs in
                groups[lhs].map { distance(x, y, $0) }.min()! < groups[rhs].map { distance(x, y, $0) }.min()!
            }!
        }
        var owned = Array(repeating: [CGRect](), count: groups.count)
        for strip in strips where Int(strip.maxX) - Int(strip.minX) >= 2 {
            let y = strip.midY
            var runStart = Int(strip.minX), owner = nearest(strip.minX + 0.5, y)
            for x in Int(strip.minX) + 1 ... Int(strip.maxX) {
                let next = x < Int(strip.maxX) ? nearest(CGFloat(x) + 0.5, y) : -1
                if next == owner { continue }
                // A one-pixel seam on each side keeps the two sets of masks from painting over each other.
                let left = runStart == Int(strip.minX) ? runStart : runStart + 1
                let right = x == Int(strip.maxX) ? x : x - 1
                if right > left {
                    owned[owner].append(CGRect(
                        x: left,
                        y: Int(strip.minY),
                        width: right - left,
                        height: Int(strip.height)
                    ))
                }
                runStart = x
                owner = next
            }
        }
        let total = strips.reduce(CGFloat.zero) { $0 + area($1) }
        // A piece of real text can own little of the interior: a caption mostly on the art beside the
        // balloon, or text squeezed into a narrow end of it. Such a piece (text at least a quarter of
        // the largest piece's, mostly off the region or with room for its text) only has to be more
        // than a sliver; a stray mark ("!?") still needs its share.
        let text = groups.map { $0.reduce(CGFloat.zero) { $0 + area($1) } }
        let largest = text.max() ?? 0
        guard groups.indices.allSatisfy({ index in
            let share = owned[index].reduce(CGFloat.zero) { $0 + area($1) }
            let inside = groups[index].reduce(CGFloat.zero) { sum, seed in
                sum + strips.reduce(0) { $0 + area(seed.intersection($1)) }
            }
            let real = text[index] > 0
                && (inside < text[index] * 0.5 || (text[index] >= largest * 0.25 && share >= inside * 1.5))
            return !owned[index].isEmpty && share >= total * (real ? 0.02 : minShare)
        }) else { return [] }
        // The strips stop a few pixels inside the outline; let line boxes keep their padding.
        return groups.indices.map { index in
            (groups[index], owned[index], owned[index].reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -6, dy: -6))
        }
    }

    /// Text boxes mostly inside this balloon's interior.
    private func boxesInside(strips: [CGRect], boxes: [CGRect]) -> [CGRect] {
        let bounds = strips.reduce(CGRect.null) { $0.union($1) }
        let area = { (rect: CGRect) in rect.isNull ? 0 : rect.width * rect.height }
        return boxes.filter { box in
            guard !box.isEmpty else { return false }
            let covered = strips.reduce(CGFloat.zero) { $0 + area(box.intersection($1)) }
            return area(box.intersection(bounds)) >= area(box) * 0.3 && covered >= area(box) * 0.45
        }
    }

    /// A blank corridor between CTD blocks can divide a connected balloon without clipping
    /// lines that the block detector missed. The OCR crops use the complete interior on each side.
    private func splitBubble(strips: [CGRect], around blocks: [CGRect], lines: [CGRect] = []) -> [CGRect] {
        guard blocks.count >= 2, !strips.isEmpty else { return [] }
        // Missed lines in the middle of a balloon must not leave a gap to cut through.
        let bridged = boxesInside(strips: strips, boxes: lines)
        let bounds = strips.reduce(CGRect.null) { $0.union($1) }
        let intersecting = blocks.filter { block in
            guard !block.isEmpty, block.intersects(bounds) else { return false }
            let overlap = block.intersection(bounds)
            return overlap.width * overlap.height >= block.width * block.height * 0.3
        }
        let contained = intersecting.filter { block in
            let covered = strips.reduce(CGFloat.zero) { area, strip in
                let overlap = block.intersection(strip)
                return area + overlap.width * overlap.height
            }
            return covered >= block.width * block.height * 0.45
        }
        guard !contained.isEmpty, intersecting.count >= 2 else { return [] }
        // A partial balloon can overlap the other block's bounding rectangle while its
        // white pixels miss that block. Clip this balloon and leave the other block to CTD.
        let candidates = contained.count >= 2 ? contained : intersecting
        let minimumGap = max(8, min(bounds.width, bounds.height) * 0.085)
        var best: (horizontal: Bool, middle: CGFloat, relativeGap: CGFloat)?
        for horizontal in [true, false] {
            let leading: (CGRect) -> CGFloat = { horizontal ? $0.minX : $0.minY }
            let trailing: (CGRect) -> CGFloat = { horizontal ? $0.maxX : $0.maxY }
            // Horizontal lines fill holes between stacked text; vertical columns between columns.
            let fillers = bridged.filter { ($0.height >= $0.width * 1.5) == horizontal }
            let sorted = (candidates + fillers).sorted { leading($0) < leading($1) }
            var end = trailing(sorted[0])
            for block in sorted.dropFirst() {
                let gap = leading(block) - end
                let distance = gap / (horizontal ? bounds.width : bounds.height)
                if gap >= minimumGap, distance > (best?.relativeGap ?? 0) {
                    best = (horizontal, (end + leading(block)) / 2, distance)
                }
                end = max(end, trailing(block))
            }
        }
        guard let best else { return [] }
        // Leave a thin shared-paper seam so the two sets of masks never paint over each other.
        let before = floor(best.middle) - 1, after = ceil(best.middle) + 1
        let parts: [CGRect] = if best.horizontal {
            [
                CGRect(x: bounds.minX, y: bounds.minY, width: before - bounds.minX, height: bounds.height),
                CGRect(x: after, y: bounds.minY, width: bounds.maxX - after, height: bounds.height),
            ]
        } else {
            [
                CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: before - bounds.minY),
                CGRect(x: bounds.minX, y: after, width: bounds.width, height: bounds.maxY - after),
            ]
        }
        return parts.filter { part in
            contained.contains { part.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        }
    }

    /// Preserve line position and reading order while keeping the artwork outside the OCR input.
    private func textCrop(from image: CGImage, masks: [CGRect]) -> CGImage? {
        let rects = masks.map { rect in
            CGRect(
                x: rect.minX * CGFloat(image.width),
                y: rect.minY * CGFloat(image.height),
                width: rect.width * CGFloat(image.width),
                height: rect.height * CGFloat(image.height)
            ).integral
        }
        let bounds = rects.reduce(CGRect.null) { $0.union($1) }
        guard !bounds.isEmpty, let context = CGContext(
            data: nil, width: Int(bounds.width), height: Int(bounds.height), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(origin: .zero, size: bounds.size))
        for rect in rects {
            guard let line = image.cropping(to: rect) else { return nil }
            context.draw(line, in: CGRect(
                x: rect.minX - bounds.minX,
                y: bounds.maxY - rect.maxY,
                width: rect.width,
                height: rect.height
            ))
        }
        return context.makeImage()
    }
}

// MARK: - WhiteRegions

private struct WhiteRegions {
    // MARK: Lifecycle

    init(image: CGImage, mask: BubblePop.Mask? = nil) throws {
        let scale = min(1, 1_600 / CGFloat(max(image.width, image.height)))
        let columns = mask?.width ?? max(1, Int(CGFloat(image.width) * scale))
        let rows = mask?.height ?? max(1, Int(CGFloat(image.height) * scale))
        let count = columns * rows
        let pixels: [UInt8] = try mask?.grayscale ?? BubblePop.grayscale(image, width: columns, height: rows)
        let membership: [Bool] = if let mask { mask.scores.map { $0 > 0 } } else { pixels.map { $0 >= 235 } }
        var labels = [Int32](repeating: 0, count: count)
        var regions: [Int32: CGRect] = [:]
        var queue: [Int] = []
        for start in 0 ..< count where membership[start] && labels[start] == 0 {
            try Task.checkCancellation()
            let label = Int32(start + 1)
            labels[start] = label
            queue.removeAll(keepingCapacity: true)
            queue.append(start)
            var index = 0
            var left = columns, right = 0, top = rows, bottom = 0
            while index < queue.count {
                let pixel = queue[index]
                index += 1
                let x = pixel % columns, y = pixel / columns
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
                if x > 0 { visit(pixel - 1) }
                if x + 1 < columns { visit(pixel + 1) }
                if y > 0 { visit(pixel - columns) }
                if y + 1 < rows { visit(pixel + columns) }
            }
            let width = right - left + 1, height = bottom - top + 1
            if let mask {
                // Keep white dialogue bubbles with enough pixels to crop. Dark or transparent
                // regions would need a different way to erase lettering.
                guard width >= 12, height >= 12, queue.count >= 60 else { continue }
                let score = queue.reduce(Float(0)) { $0 + mask.scores[$1] } / Float(queue.count)
                let whiteCount = queue.reduce(0) { $0 + (pixels[$1] >= 225 ? 1 : 0) }
                guard score >= 0.6, whiteCount * 2 >= queue.count else { continue }
                regions[label] = CGRect(x: left, y: top, width: width, height: height)
            } else if left > 0, top > 0, right + 1 < columns, bottom + 1 < rows,
                      width >= 16, height >= 16, width <= columns / 2, height <= rows / 2,
                      width * height <= count / 6, queue.count * 2 >= width * height {
                regions[label] = CGRect(x: left, y: top, width: width, height: height)
            }

            func visit(_ pixel: Int) {
                guard membership[pixel], labels[pixel] == 0 else { return }
                labels[pixel] = label
                queue.append(pixel)
            }
        }
        self.columns = columns
        self.rows = rows
        self.labels = labels
        self.regions = regions
        self.pixels = pixels
    }

    // MARK: Internal

    var width: CGFloat { CGFloat(columns) }
    var height: CGFloat { CGFloat(rows) }
    /// Every white region's label, in a fixed order (a dictionary's own order changes between launches).
    var regionIDs: [Int32] { regions.keys.sorted() }

    /// Two texts side by side whose rows the line detector joined into one box (a caption beside a
    /// balloon, two joined balloons): cut the boxes at the gutter between them, an x where every box
    /// crossing it has a run of white columns. Nil when there is no such gutter.
    func splitAtGutter(_ boxes: [CGRect]) -> [[CGRect]]? {
        let heights = boxes.filter { $0.width > $0.height }.map(\.height).sorted()
        guard boxes.count >= 2, !heights.isEmpty else { return nil }
        let lineHeight = heights[heights.count / 2]
        let runs = boxes.map { whiteColumns(in: $0, minWidth: max(3, lineHeight * 0.35)) }
        let span = boxes.reduce(CGRect.null) { $0.union($1) }
        let row = { (index: Int) in boxes[index].height <= lineHeight * 1.6 }
        // The best x: the most boxes crossed, every one white there, then the widest gap. Failing that,
        // only single rows have to be white: a block or a box over two rows is cut with them.
        func pick(_ counts: (Int) -> Bool) -> (x: CGFloat, score: [CGFloat])? {
            var best: (x: CGFloat, score: [CGFloat])?
            for x in stride(from: span.minX + lineHeight, to: span.maxX - lineHeight, by: 1) {
                let crossing = boxes.indices.filter { counts($0) && boxes[$0].minX < x && boxes[$0].maxX > x }
                guard crossing.count >= 2,
                      crossing.allSatisfy({ i in runs[i].contains { $0.contains(x) } }) else { continue }
                let open = boxes.indices.compactMap { i in runs[i].first { $0.contains(x) } }
                let score = [
                    CGFloat(crossing.count),
                    CGFloat(open.count),
                    open.map { $0.upperBound - $0.lowerBound }.max() ?? 0,
                ]
                if best.map({ score.lexicographicallyPrecedes($0.score) == false && score != $0.score }) ?? true {
                    best = (x, score)
                }
            }
            return best
        }
        // One row joining two columns (staggered texts in one balloon: "I DON'T / REMEMBER LUCKY. /
        // MOM AT"): a cut through its gap, where no other line crosses and whole lines stand on both sides.
        func joinedRow() -> (x: CGFloat, score: [CGFloat])? {
            var found: (x: CGFloat, score: [CGFloat])?
            // A line ending a few pixels past the cut does not cross it.
            let slack = lineHeight * 0.3
            for i in boxes.indices where row(i) {
                for run in runs[i] {
                    let x = (run.lowerBound + run.upperBound) / 2
                    let leftSide = boxes.filter { $0.maxX <= x + slack },
                        rightSide = boxes.filter { $0.minX >= x - slack }
                    let width = run.upperBound - run.lowerBound
                    // Whole lines on both sides; or, when one side is a single line ("OH RIGHT,"), a row on two
                    // baselines (taller than a line: two texts' rows offset) or a gap far wider than a word
                    // space, with lines beside it.
                    let oneSided = (boxes[i].height >= lineHeight * 1.3 || width >= lineHeight * 0.85)
                        && max(leftSide.count, rightSide.count) >= 2
                    // Each side a text of its own, a few letters wide.
                    let leftWidth = (leftSide + [CGRect(
                        x: boxes[i].minX,
                        y: boxes[i].minY,
                        width: run.lowerBound - boxes[i].minX,
                        height: 1
                    )])
                    .reduce(CGRect.null) { $0.union($1) }.width
                    let rightWidth = (rightSide + [CGRect(
                        x: run.upperBound,
                        y: boxes[i].minY,
                        width: boxes[i].maxX - run.upperBound,
                        height: 1
                    )])
                    .reduce(CGRect.null) { $0.union($1) }.width
                    guard !boxes.indices
                        .contains(where: { $0 != i && boxes[$0].minX < x - slack && boxes[$0].maxX > x + slack }),
                        leftSide.count >= 2 && rightSide.count >= 2 || oneSided,
                        leftWidth >= lineHeight * 2.5, rightWidth >= lineHeight * 2.5 else { continue }
                    if width > (found?.score.last ?? 0) { found = (x, [1, 1, width]) }
                }
            }
            return found
        }
        let crossed = pick { _ in true } ?? pick(row)
        let best = crossed ?? joinedRow()
        guard let cut = best?.x else { return nil }
        // A real gutter opens wide somewhere; aligned word spaces stay narrow...
        let widest = boxes.indices.compactMap { i in runs[i].first { $0.contains(cut) } }
            .map { $0.upperBound - $0.lowerBound }.max() ?? 0
        // ...and wider than a word space in the rows it cuts: the gaps after aligned words in one
        // balloon stay under half a line, while lineHeight can be small from a neighbour's tiny lettering.
        let cutHeights = boxes.filter { $0.minX < cut && $0.maxX > cut && $0.width > $0.height }.map(\.height).sorted()
        let cutRows = cutHeights.filter { $0 <= (cutHeights.first ?? 0) * 2 }
        // (A joined row is as tall as the two rows it joins, offset: measure it by the line height.)
        let cutRow = cutRows.isEmpty ? lineHeight : cutRows[cutRows.count / 2]
        let rowHeight = crossed == nil || cutRow >= lineHeight * 1.2 ? lineHeight : cutRow
        // ...and open in every row it cuts well inside: centred lines can line their word spaces up in a
        // column, but one of them stays narrow. (A row the cut only trims near its end is no witness.)
        let rowRuns = boxes.indices.filter {
            boxes[$0].width > boxes[$0].height && boxes[$0].height <= cutRow * 1.6
                && cut - boxes[$0].minX >= lineHeight && boxes[$0].maxX - cut >= lineHeight
        }
        .compactMap { i in runs[i].first { $0.contains(cut) } }.map { $0.upperBound - $0.lowerBound }
        guard widest >= lineHeight * 0.6, widest >= rowHeight * 0.55,
              (rowRuns.min() ?? rowHeight) >= rowHeight * 0.45,
              // A cut that only trims rows near their ends takes first words off one text ("W- / BE / ON").
              !rowRuns.isEmpty || crossed == nil else { return nil }
        // Letters on the cut in rows no line covers (only a block does) are a line the detector missed,
        // running across: tiny lettering's word spaces, lined up, pass for a gutter ("AGGRES- / SIVE GUYS").
        let lines = boxes.filter { $0.width > $0.height && $0.height <= lineHeight * 1.6 }
        for block in boxes where block.minX < cut && block.maxX > cut && !lines.contains(block) {
            let inked = stride(from: block.minY.rounded(.down), to: block.maxY, by: 1).filter { y in
                !lines.contains { $0.minY <= y && $0.maxY > y }
                    && inkShare(CGRect(x: cut - 1, y: y, width: 3, height: 1)) > 0
            }
            if CGFloat(inked.count) >= max(2, lineHeight * 0.3) { return nil }
        }
        var left: [CGRect] = [], right: [CGRect] = []
        for (i, box) in boxes.enumerated() {
            // (A line ending a few pixels past the cut is on its side.)
            if box.maxX <= cut + lineHeight * 0.3 { left.append(box); continue }
            if box.minX >= cut - lineHeight * 0.3 { right.append(box); continue }
            guard let run = runs[i].first(where: { $0.contains(cut) }) ?? (row(i) ? nil : cut ... cut)
            else { return nil }
            left.append(CGRect(x: box.minX, y: box.minY, width: run.lowerBound - box.minX, height: box.height))
            right.append(CGRect(x: run.upperBound, y: box.minY, width: box.maxX - run.upperBound, height: box.height))
        }
        // Each side a text of its own, a few letters wide: not just first words aligned down one text.
        let wide = { (side: [CGRect]) in side.reduce(CGRect.null) { $0.union($1) }.width >= lineHeight * 2.5 }
        guard wide(left), wide(right) else { return nil }
        return [left, right]
    }

    /// The part of the pixels in `rect` that are ink.
    func inkShare(_ rect: CGRect) -> CGFloat {
        let left = max(0, Int(rect.minX)), right = min(columns, Int(rect.maxX.rounded(.up)))
        let top = max(0, Int(rect.minY)), bottom = min(rows, Int(rect.maxY.rounded(.up)))
        guard left < right, top < bottom else { return 0 }
        var ink = 0
        for y in top ..< bottom { for x in left ..< right where pixels[y * columns + x] < 128 { ink += 1 } }
        return CGFloat(ink) / CGFloat((right - left) * (bottom - top))
    }

    func hasInk(in strips: [CGRect]) -> Bool {
        var dark = 0
        for strip in strips {
            for y in Int(strip.minY) ..< Int(strip.maxY) {
                for x in Int(strip.minX) ..< Int(strip.maxX) where pixels[y * columns + x] < 180 {
                    dark += 1
                    if dark >= 8 { return true }
                }
            }
        }
        return false
    }

    /// Runs of rows holding ink inside the strips, each as the box of its dark pixels.
    func inkBands(in strips: [CGRect]) -> [CGRect] {
        var bands: [CGRect] = []
        var current = CGRect.null
        let rows = strips.flatMap { strip in (Int(strip.minY) ..< Int(strip.maxY)).map { ($0, strip) } }
            .sorted { $0.0 < $1.0 }
        for (row, strip) in rows {
            var dark = 0, left = Int.max, right = Int.min
            for x in Int(strip.minX) ..< Int(strip.maxX) where pixels[row * columns + x] < 128 {
                dark += 1
                left = min(left, x)
                right = max(right, x + 1)
            }
            if dark >= 2 {
                let box = CGRect(x: left, y: row, width: right - left, height: 1)
                if !current.isNull, CGFloat(row) > current.maxY {
                    bands.append(current)
                    current = .null
                }
                current = current.union(box)
            } else if !current.isNull {
                bands.append(current)
                current = .null
            }
        }
        if !current.isNull { bands.append(current) }
        return bands
    }

    /// Approximates the interior with strips kept inside the detected outline.
    func interiorStrips(in label: Int32) -> [CGRect] {
        guard let region = regions[label] else { return [] }
        let top = Int(region.minY) + 2, bottom = Int(region.maxY) - 2
        let step = max(1, Int(ceil(region.height / 32)))
        return stride(from: top, to: bottom, by: step).compactMap { row in
            inside(region, label: label, top: CGFloat(row), bottom: CGFloat(min(row + step, bottom)), margin: 3)
        }
    }

    func normalized(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX / width, y: rect.minY / height, width: rect.width / width, height: rect.height / height)
    }

    func pixelRect(for rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX * width,
            y: rect.minY * height,
            width: rect.width * width,
            height: rect.height * height
        )
        .integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
    }

    func region(around box: CGRect) -> Int32? {
        var votes: [Int32: Int] = [:]
        for row in 0 ... 4 {
            for column in 0 ... 4 {
                let x = min(columns - 1, Int(box.minX + box.width * CGFloat(column) / 4))
                let y = min(rows - 1, Int(box.minY + box.height * CGFloat(row) / 4))
                let label = labels[y * columns + x]
                guard let region = regions[label], region.insetBy(dx: 1, dy: 1).contains(box) else { continue }
                votes[label, default: 0] += 1
            }
        }
        guard let best = votes.max(by: { $0.value < $1.value }), best.value >= 9 else { return nil }
        return best.key
    }

    func mask(around letters: CGRect, in label: Int32) -> CGRect? {
        guard let region = regions[label] else { return nil }
        for padding in [3.0, 2, 1, 0] {
            let box = letters.insetBy(dx: -padding, dy: -padding).integral
            if let interior = inside(region, label: label, top: box.minY, bottom: box.maxY, margin: 1),
               interior.contains(box) { return box }
        }
        return nil
    }

    /// Try different centered heights, since an oval offers more width near its middle.
    /// `stripsOnly`: one piece of a split balloon, whose bounding box can reach into the neighbour,
    /// so only rectangles inside its own strips count.
    func textArea(
        in label: Int32,
        strips: [CGRect] = [],
        clippedTo clip: CGRect? = nil,
        stripsOnly: Bool = false
    )
        -> CGRect? {
        guard let fullRegion = regions[label] else { return nil }
        let region = clip.map { fullRegion.intersection($0) } ?? fullRegion
        guard !region.isEmpty else { return nil }
        let margin = max(2, Int(min(region.width, region.height) * 0.06))
        let centered = (stripsOnly ? [] : [0.13, 0.19, 0.25]).compactMap { inset in
            inside(
                region,
                label: label,
                top: region.minY + region.height * inset,
                bottom: region.maxY - region.height * inset,
                margin: margin
            )
        }.max { $0.width * $0.height < $1.width * $1.height }
        // A tail or a taper can make every centered rectangle narrow. Search consecutive
        // interior strips for a wider rectangle that still fits inside the same shape.
        var best = centered
        for start in strips.indices {
            let first = strips[start]
            var left = first.minX, right = first.maxX, bottom = first.minY
            for strip in strips[start...] {
                guard strip.minY == bottom else { break }
                left = max(left, strip.minX)
                right = min(right, strip.maxX)
                guard left < right else { break }
                bottom = strip.maxY
                let width = right - left - CGFloat(margin)
                let height = bottom - first.minY - CGFloat(margin)
                guard width >= region.width * 0.25, height >= region.height * 0.22,
                      width * height > (best.map { $0.width * $0.height } ?? 0) else { continue }
                best = CGRect(
                    x: left + CGFloat(margin) / 2,
                    y: first.minY + CGFloat(margin) / 2,
                    width: width,
                    height: height
                )
            }
        }
        return best
    }

    // MARK: Private

    private let columns: Int
    private let rows: Int
    private let labels: [Int32]
    private let regions: [Int32: CGRect]
    private let pixels: [UInt8]

    /// Runs of columns inside `box` with no ink, away from its ends. A stroke at most three columns
    /// wide between white columns counts as white: a balloon's outline running through the gutter.
    private func whiteColumns(in box: CGRect, minWidth: CGFloat) -> [ClosedRange<CGFloat>] {
        let left = max(0, Int(box.minX)), right = min(columns, Int(box.maxX.rounded(.up)))
        let top = max(0, Int(box.minY)), bottom = min(rows, Int(box.maxY.rounded(.up)))
        guard left < right, top < bottom else { return [] }
        var ink = (left ..< right).map { x in (top ..< bottom).contains { pixels[$0 * columns + x] < 128 } }
        var index = 0
        while index < ink.count {
            guard ink[index] else { index += 1; continue }
            var end = index
            while end < ink.count, ink[end] { end += 1 }
            if end - index <= 3, index > 0, end < ink.count { for k in index ..< end { ink[k] = false } }
            index = end
        }
        var found: [ClosedRange<CGFloat>] = []
        index = 0
        while index < ink.count {
            guard !ink[index] else { index += 1; continue }
            var end = index
            while end < ink.count, !ink[end] { end += 1 }
            if index > 0, end < ink.count, CGFloat(end - index) >= minWidth {
                found.append(CGFloat(left + index) ... CGFloat(left + end))
            }
            index = end
        }
        return found
    }

    private func inside(_ region: CGRect, label: Int32, top: CGFloat, bottom: CGFloat, margin: Int) -> CGRect? {
        let firstRow = Int(ceil(top)), lastRow = Int(floor(bottom))
        guard firstRow >= Int(region.minY), lastRow <= Int(region.maxY), firstRow < lastRow else { return nil }
        var left = Int(region.minX), right = Int(region.maxX)
        for y in firstRow ..< lastRow {
            let start = y * columns + Int(region.minX)
            let row = labels[start ..< (y * columns + Int(region.maxX))]
            guard let first = row.firstIndex(of: label), let last = row.lastIndex(of: label) else { return nil }
            left = max(left, first - y * columns + margin)
            right = min(right, last - y * columns + 1 - margin)
        }
        guard right > left else { return nil }
        return CGRect(x: left, y: firstRow, width: right - left, height: lastRow - firstRow)
    }
}
