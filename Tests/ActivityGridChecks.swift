// swiftc -parse-as-library Sources/ActivityBoards.swift Tests/ActivityGridChecks.swift -o /tmp/banana-grid-checks
import Foundation

@main
struct ActivityGridChecks {
    static func main() throws {
        precondition(ActivityGrid.presets.map(\.capacity) == [1, 2, 4, 6, 16])
        // Look to focus counts the terminals shown, so a layout with empty places still follows the look.
        for (grid, count, follows) in [(ActivityGrid.single, 1, true), (.dual, 2, true), (.quad, 3, true), (.six, 4, true),
                                       (ActivityGrid(.columns, [2, 2, 1]), 4, true), (.six, 6, false), (.sixteen, 16, false), (.quad, 0, false)] {
            precondition(ActivityBoard(id: 1, grid: grid, slots: Array(0..<count)).followsGaze == follows, "\(grid.title) with \(count)")
        }
        for (saved, expected) in [(1, ActivityGrid.single), (2, .quad), (4, .sixteen)] {
            let grid = try JSONDecoder().decode(ActivityGrid.self, from: Data(String(saved).utf8))
            precondition(grid == expected)
        }
        let viewport = CGSize(width: 1000, height: 700)
        let dual = ActivityTileLayout(viewport: viewport, grid: .dual)
        precondition(dual.cardSize.width == 486 && dual.cardSize.height == 680)
        let six = ActivityTileLayout(viewport: viewport, grid: .six)
        precondition(abs(six.cardSize.width - 964.0 / 3) < 0.001 && six.cardSize.height == 336)
        precondition(dual.terminalSize.width == 470 && dual.terminalSize.height == 638)
        for grid in ActivityGrid.presets {
            let layout = ActivityTileLayout(viewport: viewport, grid: grid)
            let columns = grid.lineForm!.lines[0], rows = grid.lineForm!.lines.count
            precondition(abs(layout.cardSize.width * CGFloat(columns) + ActivityTileLayout.gap * CGFloat(columns - 1) + 20 - 1000) < 0.001)
            precondition(abs(layout.cardSize.height * CGFloat(rows) + ActivityTileLayout.gap * CGFloat(rows - 1) + 20 - 700) < 0.001)
            // Fixed layouts still fill row by row and encode as their old saved values.
            precondition(layout.frames.count == grid.capacity && layout.contentSize == viewport)
            precondition(layout.frames.enumerated().allSatisfy { i, frame in
                abs(frame.minX - (10 + CGFloat(i % columns) * (layout.cardSize.width + ActivityTileLayout.gap))) < 0.001
                    && abs(frame.minY - (10 + CGFloat(i / columns) * (layout.cardSize.height + ActivityTileLayout.gap))) < 0.001 })
            let saved = try JSONEncoder().encode(grid)
            let reread = try JSONDecoder().decode(ActivityGrid.self, from: saved)
            precondition(reread == grid)
            precondition(Int(String(decoding: saved, as: UTF8.self)) != nil)
            var boards = ActivityBoards()
            boards.reconcile(with: Array(0..<17))
            // Only the page holding the kept terminal changes; what it no longer
            // fits continues on following pages in the same layout.
            boards.setGrid(grid, keeping: 0)
            precondition(boards.current.visibleSlots.contains(0))
            let firstPages = (4 + grid.capacity - 1) / grid.capacity
            precondition(boards.current.pageCount == firstPages + 4)
            precondition((0..<firstPages).allSatisfy { boards.current.grid(on: $0) == grid })
            precondition((firstPages..<firstPages + 4).allSatisfy { boards.current.grid(on: $0) == .quad })
            precondition(Array(boards.current.slots(on: firstPages)) == [4, 5, 6, 7])
            let snapshot = try JSONEncoder().encode(boards)
            let restored = try JSONDecoder().decode(ActivityBoards.self, from: snapshot)
            precondition(restored == boards)
            boards.setPage(0)
            precondition(boards.current.paginatedSlots.map(Array.init) ==
                (0..<boards.current.pageCount).map { Array(boards.current.slots(on: $0)) })
            precondition(Array(boards.current.visibleSlots) == Array(0..<min(4, grid.capacity)))
            // Explicit pages must remain separate when switching between rectangular layouts.
            boards.insert(17, startingPage: true)
            boards.setGrid(.dual, keeping: 17)
            precondition(Array(boards.current.visibleSlots) == [17])
            boards.setGrid(.six, keeping: 17)
            precondition(Array(boards.current.visibleSlots) == [17])
        }
        // Each page keeps its own layout. Leaving the one-terminal layout joins
        // the run of one-terminal pages back into one page.
        var perPage = ActivityBoards()
        perPage.reconcile(with: Array(0..<10))
        perPage.setPage(1)
        perPage.setGrid(.dual, keeping: nil)
        precondition(perPage.current.paginatedSlots.map(Array.init) == [[0, 1, 2, 3], [4, 5], [6, 7], [8, 9]])
        precondition([0, 1, 2, 3].map { perPage.current.grid(on: $0) } == [.quad, .dual, .dual, .quad])
        precondition(perPage.current.page == 1 && perPage.current.visibleGrid == .dual)
        perPage.setGrid(.single, keeping: 5)
        precondition(perPage.current.paginatedSlots.map(Array.init) == [[0, 1, 2, 3], [4], [5], [6, 7], [8, 9]])
        precondition(Array(perPage.current.visibleSlots) == [5] && !perPage.current.isAllSingle)
        perPage.setGrid(.six, keeping: 4)
        precondition(perPage.current.paginatedSlots.map(Array.init) == [[0, 1, 2, 3], [4, 5], [6, 7], [8, 9]])
        precondition([0, 1, 2, 3].map { perPage.current.grid(on: $0) } == [.quad, .six, .dual, .quad])
        // New pages take the layout picked last; removing a terminal changes only its own page's layout.
        perPage.insert(10, startingPage: true)
        precondition(perPage.current.visibleGrid == .six)
        perPage.remove(0)
        precondition([0, 1, 2, 3, 4].map { perPage.current.grid(on: $0) } == [.automatic(3), .six, .dual, .quad, .six])
        let perPageRestored = try JSONDecoder().decode(ActivityBoards.self, from: JSONEncoder().encode(perPage))
        precondition(perPageRestored == perPage)
        // Boards saved before per-page layouts show every page in the group's layout.
        let legacy = try JSONDecoder().decode(ActivityBoard.self, from: Data(#"{"id":1,"grid":5,"slots":[0,1,2,3,4],"page":0,"pageBreaks":[1]}"#.utf8))
        precondition(legacy.paginatedSlots.map(Array.init) == [[0], [1, 2], [3, 4]])
        precondition((0..<3).allSatisfy { legacy.grid(on: $0) == .dual })
        var allSingle = ActivityBoards()
        allSingle.reconcile(with: [0, 1, 2])
        allSingle.setGrid(.single, keeping: nil)
        precondition(allSingle.current.isAllSingle && allSingle.current.pageCount == 3)

        // A detached group preserves page breaks, selection, name and layout,
        // while its terminals stop belonging to the source window.
        var source = ActivityBoards()
        source.reconcile(with: [0, 1, 2])
        source.add()
        source.rename(2, to: "Build")
        source.setIcon(2, to: "claude")
        source.move(1, to: 2)
        source.insert(3, startingPage: true)
        source.setGrid(.dual, keeping: 3)
        let original = source.current
        let detached = source.detach(2)!
        precondition(detached == original)
        precondition(source.current.slots == [0, 2] && source.selected == 1)
        let destination = ActivityBoards(board: detached)
        // Only its number changes: it is the new window's first group.
        precondition(original.number == 2 && destination.current.number == 1 && destination.selected == 2)
        var returned = destination
        returned.receiveGroup(ActivityBoard(id: 1), slots: [])
        returned.reorderGroup(1, to: 2)
        precondition(returned.boards.last == original)
        let windows = [source, destination]
        let roundTrip = try JSONDecoder().decode([ActivityBoards].self, from: JSONEncoder().encode(windows))
        precondition(roundTrip == windows)
        precondition(source.detach(999) == nil)
        _ = source.detach(1)
        precondition(source.boards.count == 1 && source.current.slots.isEmpty)

        // Receiving a whole group keeps its pages and name even when group IDs
        // and terminal shortcut slots collide with an existing window.
        var receiving = ActivityBoards()
        receiving.reconcile(with: [0, 1])
        receiving.add()
        receiving.insert(2)
        let existing = receiving.boards
        receiving.receiveGroup(detached, slots: [3, 4])
        // A group folded in the vertical tabs stays so when saved and when it moves to another window.
        var folding = ActivityBoards()
        folding.setFolded(1, true)
        let refolded = try! JSONDecoder().decode(ActivityBoards.self, from: JSONEncoder().encode(folding))
        precondition(refolded.current.isFolded == true)
        var foldedElsewhere = ActivityBoards()
        foldedElsewhere.receiveGroup(refolded.current, slots: [])
        precondition(foldedElsewhere.current.isFolded == true)
        foldedElsewhere.setFolded(foldedElsewhere.selected, false)
        precondition(foldedElsewhere.current.isFolded == nil)
        precondition(Array(receiving.boards.dropLast()) == existing)
        precondition(receiving.current.id == 3 && receiving.current.title == "Build")
        precondition(receiving.current.icon == "claude")
        precondition(receiving.current.slots == [3, 4])
        precondition(receiving.current.grid == detached.grid && receiving.current.page == detached.page)
        precondition(receiving.current.pageBreaks == detached.pageBreaks)
        precondition(Array(receiving.current.visibleSlots) == [4])
        receiving.receiveGroup(ActivityBoard(id: 1), slots: [])
        precondition(receiving.current.id == 4 && receiving.current.title == "Group \(receiving.boards.count)")
        precondition(receiving.current.slots.isEmpty)
        let groupRoundTrip = try JSONDecoder().decode(ActivityBoards.self, from: JSONEncoder().encode(receiving))
        precondition(groupRoundTrip == receiving)

        // Moving a page preserves its order and creates a page boundary at the
        // destination instead of filling the destination's partially empty page.
        var moving = ActivityBoards()
        moving.reconcile(with: [0, 1, 2, 3, 4])
        moving.add()
        moving.insert(5)
        moving.insert(6, startingPage: true)
        let beforeInvalidMove = moving
        precondition(!moving.transfer([0], from: 1, to: 1, asPage: false))
        precondition(!moving.transfer([0, 99], from: 1, to: 2, asPage: true))
        precondition(!moving.transfer([0, 0], from: 1, to: 2, asPage: true))
        precondition(moving == beforeInvalidMove)
        precondition(moving.transfer([0, 1, 2, 3], from: 1, to: 2, asPage: true))
        precondition(moving.boards[0].slots == [4])
        precondition(moving.current.slots == [5, 6, 0, 1, 2, 3])
        precondition(moving.current.pageBreaks == [1, 2])
        precondition(Array(moving.current.visibleSlots) == [0, 1, 2, 3])
        moving.setGrid(.dual, keeping: 0)
        precondition(Array(moving.current.visibleSlots) == [0, 1])
        precondition(Array(moving.current.slots(on: moving.current.page + 1)) == [2, 3])
        precondition(moving.transfer([6], from: 2, to: 1, asPage: false))
        precondition(moving.current.slots == [4, 6])
        precondition(Set(moving.boards.flatMap(\.slots)) == Set(0...6))
        let movedRoundTrip = try JSONDecoder().decode(ActivityBoards.self, from: JSONEncoder().encode(moving))
        precondition(movedRoundTrip == moving)

        var ordered = receiving
        let selectedGroup = ordered.selected
        let savedGroups = Dictionary(uniqueKeysWithValues: ordered.boards.map { ($0.id, $0) })
        precondition(ordered.reorderGroup(1, to: 4))
        precondition(ordered.boards.map(\.id) == [2, 3, 4, 1])
        precondition(ordered.reorderGroup(4, to: 2))
        precondition(ordered.boards.map(\.id) == [4, 2, 3, 1])
        precondition(ordered.selected == selectedGroup)
        precondition(ordered.boards.map(\.number) == [1, 2, 3, 4])
        // Only the numbers changed: in their old order the groups are as before.
        var restored = ordered
        restored.reorderGroup(1, to: 4)
        restored.reorderGroup(4, to: 3)
        precondition(restored.boards.map(\.id) == [1, 2, 3, 4])
        precondition(Dictionary(uniqueKeysWithValues: restored.boards.map { ($0.id, $0) }) == savedGroups)
        precondition(!ordered.reorderGroup(4, to: 4) && !ordered.reorderGroup(99, to: 1))

        // Removing the only terminal on an earlier page must not shift the drop
        // into a later page. Existing page membership stays intact.
        var paged = ActivityBoards()
        paged.reconcile(with: [0])
        paged.insert(1, startingPage: true)
        paged.insert(2)
        paged.insert(3, startingPage: true)
        precondition(paged.transfer([0], from: 1, to: 1, asPage: false, on: 1))
        precondition(Array(paged.current.visibleSlots) == [1, 2, 0])
        precondition(Array(paged.current.slots(on: 1)) == [3])
        precondition(paged.transfer([3], from: 1, to: 1, asPage: false, on: 0))
        precondition(Array(paged.current.visibleSlots) == [1, 2, 0, 3])
        paged.add()
        paged.insert(4)
        precondition(paged.transfer([4], from: 2, to: 1, asPage: false, on: 0))
        // A full page makes room instead of pushing a terminal onto the next one.
        precondition(Array(paged.current.visibleSlots) == [1, 2, 0, 3, 4])
        precondition(paged.current.visibleGrid == .automatic(5) && paged.current.pageCount == 1)
        paged.insert(6, startingPage: true)
        let beforeInvalidPage = paged
        precondition(!paged.transfer([4], from: 1, to: 1, asPage: false, on: 0))
        precondition(!paged.transfer([4], from: 1, to: 2, asPage: false, on: 99))
        precondition(!paged.transfer([4], from: 1, to: 2, asPage: true, on: 0))
        precondition(paged == beforeInvalidPage)
        // Cross-window receipt uses the same page placement after slot remapping.
        paged.receive([5], in: 1, asPage: false, on: 1)
        precondition(Array(paged.current.visibleSlots) == [6, 5])
        precondition(Set(paged.boards.flatMap(\.slots)) == Set(0...6))
        for model in [ordered, paged] {
            let restored = try JSONDecoder().decode(ActivityBoards.self, from: JSONEncoder().encode(model))
            precondition(restored == model)
        }

        var pageOrder = ActivityBoards()
        pageOrder.reconcile(with: [0, 1])
        pageOrder.insert(2, startingPage: true)
        pageOrder.insert(3, startingPage: true)
        pageOrder.insert(4)
        pageOrder.setPage(1)
        precondition(pageOrder.reorderPage(in: 1, from: 0, to: 2))
        precondition(pageOrder.current.slots == [2, 3, 4, 0, 1])
        precondition(Array(pageOrder.current.visibleSlots) == [2] && pageOrder.current.page == 0)
        precondition(pageOrder.reorderPage(in: 1, from: 2, to: 0))
        precondition(pageOrder.current.slots == [0, 1, 2, 3, 4])
        precondition(Array(pageOrder.current.visibleSlots) == [2] && pageOrder.current.page == 1)
        let beforeInvalidReorder = pageOrder
        precondition(!pageOrder.reorderPage(in: 1, from: 0, to: 0))
        precondition(!pageOrder.reorderPage(in: 1, from: 3, to: 0))
        precondition(pageOrder == beforeInvalidReorder)

        // A panel title can target a terminal in another page. Moving the only
        // terminal of an earlier page still targets the original destination.
        precondition(pageOrder.transfer([2], from: 1, to: 1, asPage: false, relativeTo: 4))
        precondition(Array(pageOrder.current.visibleSlots) == [3, 2, 4])
        precondition(Array(pageOrder.current.slots(on: 0)) == [0, 1])
        precondition(pageOrder.transfer([3], from: 1, to: 1, asPage: false, relativeTo: 4))
        precondition(Array(pageOrder.current.visibleSlots) == [2, 4, 3])
        pageOrder.add()
        pageOrder.insert(5)
        precondition(pageOrder.transfer([5], from: 2, to: 1, asPage: false, relativeTo: 0))
        precondition(Array(pageOrder.current.visibleSlots) == [5, 0, 1])
        let beforeInvalidTarget = pageOrder
        precondition(!pageOrder.transfer([5], from: 1, to: 2, asPage: false, relativeTo: 99))
        precondition(pageOrder == beforeInvalidTarget)
        let pageOrderRestored = try JSONDecoder().decode(ActivityBoards.self, from: JSONEncoder().encode(pageOrder))
        precondition(pageOrderRestored == pageOrder)

        // Closing a group removes every page and slot, without merging any of
        // them into either neighbor or changing the neighbor's layout.
        var closingGroups = ActivityBoards()
        closingGroups.reconcile(with: [0, 1])
        closingGroups.add()
        closingGroups.insert(2)
        closingGroups.insert(3, startingPage: true)
        closingGroups.add()
        closingGroups.insert(4)
        let survivors = closingGroups.boards.filter { $0.id != 2 }
        closingGroups.select(2)
        closingGroups.close(2)
        precondition(closingGroups.boards.map(\.id) == survivors.map(\.id) && closingGroups.selected == 3)
        precondition(closingGroups.boards.map(\.title) == ["Group 1", "Group 2"], "later groups move up a number")
        for (board, before) in zip(closingGroups.boards, survivors) {
            precondition(board.slots == before.slots && board.grid == before.grid && board.page == before.page
                         && board.pageBreaks == before.pageBreaks && board.pageGrids == before.pageGrids)
        }
        precondition(Set(closingGroups.boards.flatMap(\.slots)) == [0, 1, 4])
        closingGroups.close(1)
        precondition(closingGroups.current.slots == [4])
        closingGroups.close(3)
        precondition(closingGroups.boards.count == 1 && closingGroups.current.slots.isEmpty)
        let closedRoundTrip = try JSONDecoder().decode(ActivityBoards.self, from: JSONEncoder().encode(closingGroups))
        precondition(closedRoundTrip == closingGroups)
        precondition(closingGroups.current.paginatedSlots.count == 1 && closingGroups.current.paginatedSlots[0].isEmpty)
        // Flexible layouts: one tall terminal beside a stack of five.
        let stack = ActivityGrid(.columns, [1, 5])
        precondition(stack.capacity == 6 && !stack.isPreset && stack.title == "Columns 1 + 5")
        precondition(stack.lineForm!.axis == .columns && stack.lineForm!.lines == [1, 5])
        let stackLayout = ActivityTileLayout(viewport: viewport, grid: stack)
        let tall = stackLayout.frames[0], small = Array(stackLayout.frames.dropFirst())
        let g = ActivityTileLayout.gap
        let halfW = (980 - g) / 2
        precondition(tall.height == 680 && abs(tall.width - halfW) < 0.001 && tall.minX == 10)
        precondition(small.allSatisfy { abs($0.minX - (10 + halfW + g)) < 0.001 && abs($0.width - halfW) < 0.001 })
        precondition(abs(small[0].height - (680 - 4 * g) / 5) < 0.001)
        precondition(zip(small, small.dropFirst()).allSatisfy { abs($1.minY - $0.maxY - g) < 0.001 })
        // One gap between the columns, four inside the stack.
        let columnGap = stackLayout.dividers.first { $0.path.isEmpty }!
        precondition(stackLayout.dividers.count == 5 && abs(columnGap.frame.minX - (10 + halfW)) < 0.001)
        // Dragging a gap resizes its two sides, never below a usable card.
        let wider = stackLayout.resized(columnGap, by: 194)
        let widerLayout = ActivityTileLayout(viewport: viewport, grid: wider)
        precondition(abs(widerLayout.frames[0].width - (halfW + 194)) < 0.01 && abs(widerLayout.frames[1].width - (halfW - 194)) < 0.01)
        let squeezed = stackLayout.resized(columnGap, by: 5000)
        precondition(abs(ActivityTileLayout(viewport: viewport, grid: squeezed).frames[1].width - 120) < 0.01)
        let rowGap = stackLayout.dividers.first { $0.path == [1] && $0.index == 0 }!
        let taller = ActivityTileLayout(viewport: viewport, grid: stackLayout.resized(rowGap, by: 40))
        let stackUnitH = (680.0 - 4 * g) / 5
        precondition(abs(taller.frames[1].height - (stackUnitH + 40)) < 0.01 && abs(taller.frames[2].height - (stackUnitH - 40)) < 0.01)
        precondition(ActivityTileLayout(viewport: viewport, grid: wider).evened(ActivityTileLayout(viewport: viewport, grid: wider).dividers[0]) == stack)
        precondition(wider.hasCustomSizes && wider.evened == stack && ActivityGrid(.columns, [1, 5], weights: [2, 2]) == stack)
        // The column gaps of a grid's rows line up into one line, top to bottom,
        // like the gap between the rows that runs the full width.
        let quadLayout = ActivityTileLayout(viewport: viewport, grid: .quad)
        let quadLines = quadLayout.dividerLines
        precondition(quadLayout.dividers.count == 3 && quadLines.count == 2)
        let columnLine = quadLines.first { $0.direction == .horizontal }!
        precondition(columnLine.dividers.count == 2 && columnLine.frame.minY == 10 && columnLine.frame.maxY == 690)
        let shifted = ActivityTileLayout(viewport: viewport, grid: quadLayout.resized(columnLine, by: 100))
        precondition(abs(shifted.frames[0].width - (halfW + 100)) < 0.01 && abs(shifted.frames[2].width - (halfW + 100)) < 0.01)
        precondition(shifted.dividerLines.count == 2)
        // The whole line stops where its tightest part must.
        let pinned = ActivityTileLayout(viewport: viewport, grid: quadLayout.resized(columnLine, by: 5000))
        precondition(abs(pinned.frames[1].width - 120) < 0.01 && abs(pinned.frames[3].width - 120) < 0.01)
        precondition(shifted.evened(shifted.dividerLines.first { $0.direction == .horizontal }!) == .quad)
        // A tab dragged along its row: the others make room where it would land.
        let tabs = [(0, 100), (104, 60), (168, 200)].map { CGRect(x: CGFloat($0.0), y: 0, width: CGFloat($0.1), height: 30) }
        func landing(_ origin: Int, _ travel: CGFloat, current: Int? = nil) -> Int {
            TabRowReorder.target(tabs, origin: origin, current: current ?? origin, travel: travel)
        }
        precondition(landing(0, 0) == 0 && landing(0, 30) == 0 && landing(0, 40) == 1 && landing(0, 5000) == 2)
        precondition(landing(2, -20) == 2 && landing(2, -40) == 1 && landing(2, -5000) == 0 && landing(1, -5000) == 0)
        // Around a neighbor's middle the current place holds.
        precondition(landing(0, 34, current: 0) == 0 && landing(0, 34, current: 1) == 1)
        for origin in tabs.indices {
            for target in tabs.indices {
                // Shifted, the tabs stand exactly where the new order puts them.
                let offsets = TabRowReorder.offsets(tabs, origin: origin, target: target)
                var order = Array(tabs.indices)
                order.insert(order.remove(at: origin), at: target)
                var x: CGFloat = 0
                for i in order {
                    precondition(abs(tabs[i].minX + offsets[i] - x) < 0.001)
                    x += tabs[i].width + 4
                }
            }
        }
        // Rows whose columns don't line up keep separate gaps.
        let uneven = ActivityTileLayout(viewport: viewport, grid: ActivityGrid(.rows, [2, 3]))
        precondition(uneven.dividerLines.count == uneven.dividers.count)
        // Rows fill left to right; a crowded column scrolls instead of shrinking cards away.
        let rows = ActivityTileLayout(viewport: viewport, grid: ActivityGrid(.rows, [1, 3]))
        precondition(rows.frames[0].width == 980 && abs(rows.frames[1].minY - (10 + (680 - g) / 2 + g)) < 0.001)
        let crowded = ActivityTileLayout(viewport: viewport, grid: ActivityGrid(.columns, [8]))
        let minH = ActivityTileLayout.minimumCard.height
        precondition(crowded.frames.allSatisfy { $0.height == minH } && crowded.contentSize.height == 8 * minH + 7 * g + 20)
        // Counts and line numbers stay in range; one terminal is always the single layout,
        // and a stack of single terminals reads the same as rows or a column.
        precondition(ActivityGrid(.columns, [1]) == .single && ActivityGrid(.columns, []) == .single)
        precondition(ActivityGrid(.columns, [0, 99, 1, 1, 1, 1, 1, 1]).capacity == 13)
        precondition(ActivityGrid(.rows, [1, 1, 1]) == ActivityGrid(.columns, [3]))
        // Custom layouts save with their sizes and restore through a whole board.
        let encoded = try JSONEncoder().encode(wider)
        let decoded = try JSONDecoder().decode(ActivityGrid.self, from: encoded)
        precondition(decoded == wider)
        var flexible = ActivityBoards()
        flexible.reconcile(with: Array(0..<9))
        flexible.setGrid(stack, keeping: 0)
        // Only the page holding the kept terminal takes the layout.
        precondition(flexible.current.paginatedSlots.map(Array.init) == [[0, 1, 2, 3], [4, 5, 6, 7], [8]])
        precondition(flexible.current.grid(on: 0) == stack && flexible.current.grid(on: 1) == .quad)
        flexible.setPage(1)
        flexible.setLayout(wider, on: 0)
        flexible.setLayout(.single, on: 1)
        precondition(flexible.current.page == 1 && flexible.current.grid(on: 0) == wider && flexible.current.grid(on: 1) == .quad)
        precondition(flexible.current.paginatedSlots.map(Array.init) == [[0, 1, 2, 3], [4, 5, 6, 7], [8]])
        let flexibleRestored = try JSONDecoder().decode(ActivityBoards.self, from: JSONEncoder().encode(flexible))
        precondition(flexibleRestored == flexible)

        // Dropping a terminal on another's edge splits that terminal's card in two.
        func board(_ grid: ActivityGrid, _ count: Int) -> ActivityBoards {
            ActivityBoards(board: ActivityBoard(id: 1, grid: grid, slots: Array(0..<count)))
        }
        func frames(_ boards: ActivityBoards) -> [Int: CGRect] {
            let layout = ActivityTileLayout(viewport: viewport, grid: boards.current.visibleGrid)
            return Dictionary(uniqueKeysWithValues: zip(boards.current.visibleSlots, layout.frames))
        }
        // In a 2×2 grid, dropping 3 below 0 halves 0's card: 1 and 2 keep theirs,
        // and nothing spans the full width.
        var dropping = board(.quad, 4)
        let before = frames(dropping)
        precondition(dropping.drop(3, onto: 0, zone: .bottom))
        var after = frames(dropping)
        precondition(dropping.current.visibleGrid.capacity == 4)
        precondition(after[1] == before[1] && after[0]!.width == before[0]!.width && after[3]!.width == before[0]!.width)
        precondition(after[0]!.minY == before[0]!.minY && after[3]!.minX == before[0]!.minX && after[3]!.minY > after[0]!.maxY)
        precondition(abs(after[0]!.height + after[3]!.height + g - before[0]!.height) < 0.01)
        precondition(after[2]!.width == before[0]!.width * 2 + g)
        // To the right of a card in a stack: only that card halves sideways.
        dropping = board(ActivityGrid(.columns, [1, 3]), 4)
        let stackBefore = frames(dropping)
        precondition(dropping.drop(0, onto: 2, zone: .right))
        after = frames(dropping)
        precondition(after[1]!.width == 980 && after[3]!.width == 980 && after[2]!.minY == stackBefore[2]!.minY)
        precondition(after[0]!.minY == after[2]!.minY && after[0]!.minX > after[2]!.maxX && abs(after[0]!.width - after[2]!.width) < 0.01)
        precondition(dropping.current.visibleSlots.map { $0 } == [1, 2, 0, 3])
        // Above or below a card in a column, every terminal in the column takes the
        // same height, even after a resize; the column it left closes up.
        dropping = board(ActivityGrid(.columns, [1, 2]), 3)
        dropping.setLayout(ActivityTileLayout(viewport: viewport, grid: dropping.current.visibleGrid)
            .resized(ActivityTileLayout(viewport: viewport, grid: dropping.current.visibleGrid).dividers.first { $0.path == [1] }!, by: 120), on: 0)
        precondition(dropping.current.visibleGrid.hasCustomSizes)
        precondition(dropping.drop(0, onto: 1, zone: .top))
        precondition(dropping.current.visibleGrid == ActivityGrid(.columns, [3]))
        precondition(dropping.current.visibleSlots.map { $0 } == [0, 1, 2])
        after = frames(dropping)
        precondition(after.values.allSatisfy { abs($0.height - after[0]!.height) < 0.01 } && after[0]!.width == 980)
        dropping = board(ActivityGrid(.columns, [2, 2]), 4)
        precondition(dropping.drop(0, onto: 3, zone: .bottom))
        after = frames(dropping)
        precondition(dropping.current.visibleSlots.map { $0 } == [1, 2, 3, 0])
        precondition([2, 3, 0].allSatisfy { abs(after[$0]!.height - (680.0 - 2 * g) / 3) < 0.01 } && after[1]!.height == 680)
        // From one terminal, edges build layouts; emptied splits close up.
        dropping = board(ActivityGrid(.rows, [2]), 2)
        precondition(dropping.drop(1, onto: 0, zone: .bottom))
        precondition(dropping.current.visibleGrid == ActivityGrid(.columns, [2]))
        precondition(dropping.drop(0, onto: 1, zone: .right))
        precondition(dropping.current.visibleGrid == .dual && dropping.current.visibleSlots.map { $0 } == [1, 0])
        // Swapping keeps the layout, even across pages.
        dropping = board(ActivityGrid(.columns, [1, 2]), 5)
        precondition(dropping.current.paginatedSlots.map(Array.init) == [[0, 1, 2], [3, 4]])
        precondition(dropping.drop(4, onto: 0, zone: .swap))
        precondition(dropping.current.paginatedSlots.map(Array.init) == [[4, 1, 2], [3, 0]])
        precondition(dropping.current.grid(on: 0) == ActivityGrid(.columns, [1, 2]))
        // From another page: it leaves its page and splits the target here.
        precondition(dropping.drop(3, onto: 1, zone: .bottom))
        precondition(dropping.current.paginatedSlots.map(Array.init) == [[4, 1, 3, 2], [0]])
        precondition(dropping.current.grid(on: 0).capacity == 4)
        // Itself, and targets outside every group, are refused untouched.
        let untouched = dropping
        precondition(!dropping.drop(0, onto: 0, zone: .left) && !dropping.drop(0, onto: 99, zone: .left) && dropping == untouched)
        // Cards left empty close up, so a page that was not full still fills the window.
        dropping = board(.quad, 3)
        precondition(dropping.drop(2, onto: 1, zone: .bottom))
        after = frames(dropping)
        precondition(dropping.current.visibleGrid.capacity == 3 && dropping.current.visibleSlots.map { $0 } == [0, 1, 2])
        precondition(after[0]!.height == 680 && abs(after[1]!.height + after[2]!.height + g - 680) < 0.01)
        // A terminal from another window splits the target like one from this group.
        dropping = board(.dual, 2)
        precondition(dropping.accepts(onto: 1, zone: .bottom) && !dropping.accepts(onto: 99, zone: .bottom))
        precondition(dropping.drop(7, onto: 1, zone: .bottom))
        precondition(dropping.current.visibleGrid == ActivityGrid(.columns, [1, 2]) && dropping.current.visibleSlots.map { $0 } == [0, 1, 7])
        // Swapped in from elsewhere, it takes the target's place and the rest move along.
        precondition(dropping.drop(8, onto: 0, zone: .swap) && dropping.current.slots == [8, 0, 1, 7])
        // From another group in this window: it leaves that group.
        var groups = board(.dual, 2)
        groups.add()
        groups.insert(5)
        precondition(groups.drop(5, onto: 0, zone: .right))
        precondition(groups.current.id == 1 && groups.current.slots == [0, 5, 1] && groups.boards[1].slots.isEmpty)
        precondition(groups.current.visibleGrid.capacity == 3)
        // Closing a terminal closes up its card: the rest fill the window, while the
        // page keeps its layout, so the next terminal reopens the card.
        func filled(_ boards: ActivityBoards) -> ActivityTileLayout {
            ActivityTileLayout(viewport: viewport, grid: boards.current.visibleGrid, count: boards.current.visibleSlots.count)
        }
        let threeColumns = ActivityGrid(.columns, [2, 2, 1], weights: [0.4, 0.35, 0.25])
        var closing = board(threeColumns, 5)
        let full = filled(closing).frames
        closing.remove(4)
        var rest = filled(closing)
        precondition(rest.frames.count == 4 && rest.frames.map(\.maxX).max()! == 990 && rest.frames.map(\.maxY).max()! == 690)
        precondition(abs(rest.frames[0].width / rest.frames[2].width - 0.4 / 0.35) < 0.001)
        // Dragging the remaining gap still follows the pointer and keeps the empty card's share.
        let gapLine = rest.dividerLines.first { $0.direction == .horizontal }!
        let dragged = rest.resized(gapLine, by: 50)
        precondition(dragged.capacity == 5)
        closing.setLayout(dragged, on: 0)
        precondition(abs(filled(closing).frames[0].width - rest.frames[0].width - 50) < 0.01)
        let limit = ActivityTileLayout(viewport: viewport, grid: rest.resized(gapLine, by: 5000), count: 4)
        precondition(abs(limit.frames[2].width - 120) < 0.01)
        closing.setLayout(threeColumns, on: 0)
        closing.insert(9)
        precondition(filled(closing).frames == full && closing.current.pageCount == 1)
        // Down to one terminal, it takes the whole page; a short row fills its width.
        closing = board(.quad, 4)
        closing.remove(1)
        rest = filled(closing)
        precondition(rest.frames.count == 3 && rest.frames[2].width == 980)
        closing.remove(0)
        closing.remove(2)
        precondition(filled(closing).frames == [CGRect(x: 10, y: 10, width: 980, height: 680)] && filled(closing).dividers.isEmpty)
        // Split layouts are not lines, save whole, and even out on request.
        dropping = board(.quad, 4)
        precondition(dropping.drop(3, onto: 0, zone: .bottom))
        let split = dropping.current.visibleGrid
        precondition(split.lineForm == nil && split.title == "Custom · 4 terminals")
        let splitRestored = try JSONDecoder().decode(ActivityBoards.self, from: JSONEncoder().encode(dropping))
        precondition(splitRestored == dropping)
        // New terminals stay on the page, which follows their number up and down.
        precondition(ActivityGrid.presets.allSatisfy(\.isAutomatic) && (1...ActivityGrid.maxTerminals).allSatisfy { ActivityGrid.automatic($0).capacity == $0 })
        precondition([3, 5, 7, 10].map { ActivityGrid.automatic($0) } == [[2, 1], [3, 2], [3, 2, 2], [4, 3, 3]].map { ActivityGrid(.rows, $0) })
        var growing = ActivityBoards()
        for slot in 0..<ActivityGrid.maxTerminals {
            growing.insert(slot)
            precondition(growing.current.pageCount == 1 && growing.current.visibleSlots.count == slot + 1)
            precondition(slot == 0 || growing.current.visibleGrid == .automatic(slot + 1))
        }
        growing.insert(99)
        precondition(growing.current.pageCount == 2 && Array(growing.current.visibleSlots) == [99])
        growing.setPage(0)
        for slot in (1..<ActivityGrid.maxTerminals).reversed() {
            growing.remove(slot)
            precondition(growing.current.visibleGrid == .automatic(max(2, slot)))
        }
        // From the middle page, the others keep their terminals and layouts.
        growing = board(.quad, 4)
        growing.insert(4, startingPage: true)
        growing.insert(5, startingPage: true)
        growing.setPage(0)
        growing.insert(6)
        precondition(growing.current.paginatedSlots.map(Array.init) == [[0, 1, 2, 3, 6], [4], [5]] && growing.current.page == 0)
        // Reordering within a page leaves its layout alone.
        let ordering = growing.current.visibleGrid
        precondition(growing.transfer([6], from: 1, to: 1, asPage: false, relativeTo: 0))
        precondition(growing.current.visibleGrid == ordering && Array(growing.current.visibleSlots) == [6, 0, 1, 2, 3])
        // One terminal per page: a new one joins the page it was opened on.
        growing = board(.single, 3)
        growing.setPage(1)
        growing.insert(3)
        precondition(growing.current.paginatedSlots.map(Array.init) == [[0], [1, 3], [2]] && growing.current.visibleGrid == .dual)
        // A page larger than the destination group's layout arrives as one page.
        growing = board(.automatic(5), 5)
        growing.add()
        precondition(growing.transfer([0, 1, 2, 3, 4], from: 1, to: 2, asPage: true))
        precondition(growing.current.pageCount == 1 && growing.current.visibleGrid == .automatic(5))
        // An arranged page keeps its other cards and sizes: only the largest one splits.
        growing = board(ActivityGrid(.columns, [1, 2], weights: [0.7, 0.3]), 3)
        let arranged = frames(growing)
        growing.insert(3)
        let split4 = frames(growing)
        precondition(growing.current.pageCount == 1 && Array(growing.current.visibleSlots) == [0, 3, 1, 2])
        precondition([1, 2].allSatisfy { abs(split4[$0]!.height - arranged[$0]!.height) < 0.01 } && split4[0]!.minX == arranged[0]!.minX)
        // A group showing one of the app's pages takes its name until it gets a terminal.
        var pages = board(.quad, 1)
        pages.setAppPage(.keys)
        precondition(pages.current.appPage == nil, "a group with terminals stays one")
        pages.add()
        pages.setAppPage(.settings)
        precondition(pages.current.title == "Settings")
        pages.add()
        precondition(pages.numbered.map(\.id) == [1, 3], "app pages take no number")
        precondition(pages.boards.map(\.title) == ["Group 1", "Settings", "Group 2"], "default names follow the numbers")
        var moved = pages
        moved.reorderGroup(3, to: 1)
        precondition(moved.boards.map(\.title) == ["Group 1", "Group 2", "Settings"] && moved.boards.map(\.id) == [3, 1, 2])
        moved.close(3)
        precondition(moved.boards.map(\.title) == ["Group 1", "Settings"])
        pages.close(3)
        pages.select(2)
        let savedPages = try! JSONDecoder().decode(ActivityBoards.self, from: JSONEncoder().encode(pages))
        precondition(savedPages == pages && savedPages.current.appPage == .settings)
        var otherWindow = board(.quad, 1)
        otherWindow.add()
        otherWindow.receiveGroup(pages.current, slots: [])
        precondition(otherWindow.current.id == 3 && otherWindow.current.appPage == .settings && otherWindow.current.customTitle == nil)
        pages.rename(2, to: "Mine")
        precondition(pages.current.title == "Mine")
        pages.insert(1)
        precondition(pages.current.appPage == nil)
        print("Terminal drops, flexible layouts, grid geometry, legacy persistence, pagination and focus checks passed.")
    }
}
