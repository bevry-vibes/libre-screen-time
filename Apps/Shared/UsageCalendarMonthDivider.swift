import SwiftUI
import LibreScreenTimeCore

struct UsageCalendarMonthDivider: View {
	@Environment(\.colorScheme) private var colorScheme
	let timeline: UsageCalendarTimeline
	let cellHeight: CGFloat
	let cellSpacing: CGFloat
	let weekColumnWidth: CGFloat
	let monthColumnWidth: CGFloat
	let verticalPadding: CGFloat
	let horizontalPadding: CGFloat
	let calendar: Calendar

	private struct Vertex: Hashable {
		let x: Int
		let y: Int
	}

	private struct Segment {
		let start: CGPoint
		let end: CGPoint
		let startVertex: Vertex
		let endVertex: Vertex
	}

	var body: some View {
		Canvas { context, size in
			guard let firstMonth = timeline.months.first?.monthStart else { return }
			let alternateRanges: [(start: Date, end: Date)] = timeline.months.compactMap { month in
				guard UsageCalendar.isAlternateMonth(month.monthStart, relativeTo: firstMonth, calendar: calendar) else { return nil }
				return (month.monthStart, month.monthEnd)
			}
			let rowCount = timeline.weeks.count
			guard !alternateRanges.isEmpty, rowCount > 0 else { return }
			let columnCount = 8
			var cells = Array(repeating: Array(repeating: false, count: columnCount), count: rowCount)
			for (rowIndex, week) in timeline.weeks.enumerated() {
				let weekEnd = UsageWeekCalendar.weekEnd(startingAt: week.weekStart, calendar: calendar)
				cells[rowIndex][0] = alternateRanges.contains { range in
					week.weekStart < range.end && weekEnd > range.start
				}
				for (dayIndex, cell) in week.days.enumerated() where dayIndex < 7 {
					cells[rowIndex][1 + dayIndex] = UsageCalendar.isAlternateMonth(cell.date, relativeTo: firstMonth, calendar: calendar)
				}
			}
			let gridX = horizontalPadding + monthColumnWidth + cellSpacing
			let gridWidth = size.width - 2 * horizontalPadding - monthColumnWidth - cellSpacing
			let dayWidth = max(1, (gridWidth - weekColumnWidth - 7 * cellSpacing) / 7)
			let expand = cellSpacing / 2
			var xBounds: [CGFloat] = [gridX - expand, gridX + weekColumnWidth + expand]
			for dayIndex in 0..<7 {
				let right = gridX + weekColumnWidth + cellSpacing + CGFloat(dayIndex) * (dayWidth + cellSpacing) + dayWidth + expand
				xBounds.append(right)
			}
			let yBounds: [CGFloat] = (0...rowCount).map { row in
				verticalPadding + CGFloat(row) * (cellHeight + cellSpacing) - expand
			}

			let scale: CGFloat = 1000
			func vertex(_ point: CGPoint) -> Vertex {
				Vertex(x: Int((point.x * scale).rounded()), y: Int((point.y * scale).rounded()))
			}
			func makeSegment(_ start: CGPoint, _ end: CGPoint) -> Segment {
				Segment(start: start, end: end, startVertex: vertex(start), endVertex: vertex(end))
			}
			var segments: [Segment] = []
			if rowCount > 1 {
				for row in 1..<rowCount {
					var column = 0
					while column < columnCount {
						if cells[row - 1][column] != cells[row][column] {
							let startColumn = column
							while column < columnCount && cells[row - 1][column] != cells[row][column] {
								column += 1
							}
							segments.append(makeSegment(
								CGPoint(x: xBounds[startColumn], y: yBounds[row]),
								CGPoint(x: xBounds[column], y: yBounds[row])
							))
						} else {
							column += 1
						}
					}
				}
			}
			for column in 1..<columnCount {
				var row = 0
				while row < rowCount {
					if cells[row][column - 1] != cells[row][column] {
						let startRow = row
						while row < rowCount && cells[row][column - 1] != cells[row][column] {
							row += 1
						}
						segments.append(makeSegment(
							CGPoint(x: xBounds[column], y: yBounds[startRow]),
							CGPoint(x: xBounds[column], y: yBounds[row])
						))
					} else {
						row += 1
					}
				}
			}
			guard !segments.isEmpty else { return }

			var adjacency: [Vertex: [Int]] = [:]
			for (index, segment) in segments.enumerated() {
				adjacency[segment.startVertex, default: []].append(index)
				adjacency[segment.endVertex, default: []].append(index)
			}
			var visited = Set<Int>()
			let cornerRadius: CGFloat = 12
			var path = Path()
			for startIndex in segments.indices where !visited.contains(startIndex) {
				var component = Set<Int>()
				var stack = [startIndex]
				visited.insert(startIndex)
				while let index = stack.popLast() {
					component.insert(index)
					for point in [segments[index].startVertex, segments[index].endVertex] {
						for neighbor in adjacency[point] ?? [] where !visited.contains(neighbor) {
							visited.insert(neighbor)
							stack.append(neighbor)
						}
					}
				}
				func degree(_ point: Vertex) -> Int {
					(adjacency[point] ?? []).filter { component.contains($0) }.count
				}
				let vertexCandidates = component.flatMap { [segments[$0].startVertex, segments[$0].endVertex] }
				guard let startVertex = vertexCandidates.first(where: { degree($0) == 1 }) else { continue }
				var points: [CGPoint] = []
				var currentVertex = startVertex
				var usedSegments = Set<Int>()
				while let nextIndex = (adjacency[currentVertex] ?? []).first(where: { component.contains($0) && !usedSegments.contains($0) }) {
					usedSegments.insert(nextIndex)
					let segment = segments[nextIndex]
					if currentVertex == segment.startVertex {
						points.append(segment.start)
						points.append(segment.end)
						currentVertex = segment.endVertex
					} else {
						points.append(segment.end)
						points.append(segment.start)
						currentVertex = segment.startVertex
					}
				}
				var simplified: [CGPoint] = []
				for point in points {
					if let last = simplified.last, abs(last.x - point.x) < 0.001, abs(last.y - point.y) < 0.001 { continue }
					simplified.append(point)
				}
				if simplified.count >= 3 {
					var result = [simplified[0]]
					for index in 1..<(simplified.count - 1) {
						let a = result[result.count - 1]
						let b = simplified[index]
						let c = simplified[index + 1]
						let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
						if abs(cross) > 0.001 { result.append(b) }
					}
					if let last = simplified.last { result.append(last) }
					simplified = result
				}
				guard let first = simplified.first, let last = simplified.last, simplified.count >= 2 else { continue }
				path.move(to: first)
				if simplified.count == 2 {
					path.addLine(to: last)
				} else {
					for index in 1..<(simplified.count - 1) {
						let previous = simplified[index - 1]
						let current = simplified[index]
						let next = simplified[index + 1]
						let incoming = CGPoint(x: current.x - previous.x, y: current.y - previous.y)
						let outgoing = CGPoint(x: next.x - current.x, y: next.y - current.y)
						let incomingLength = hypot(incoming.x, incoming.y)
						let outgoingLength = hypot(outgoing.x, outgoing.y)
						guard incomingLength > 0.001, outgoingLength > 0.001 else { continue }
						let radius = min(cornerRadius, incomingLength / 2, outgoingLength / 2)
						let start = CGPoint(
							x: current.x - incoming.x / incomingLength * radius,
							y: current.y - incoming.y / incomingLength * radius
						)
						let end = CGPoint(
							x: current.x + outgoing.x / outgoingLength * radius,
							y: current.y + outgoing.y / outgoingLength * radius
						)
						path.addLine(to: start)
						path.addQuadCurve(to: end, control: current)
					}
					path.addLine(to: last)
				}
			}
			context.stroke(
				path,
				with: .color(ScreenTimePalette.monthDivider(for: colorScheme)),
				style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
			)
		}
	}
}
