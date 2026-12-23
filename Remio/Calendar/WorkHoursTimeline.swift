import RemioCore
import SwiftUI

/// The working week as bars on a time line (A2MacVolnyCas): a switch for each day, the bar's ends and middle drag in
/// quarter hours. Further ranges of a day (from the web) show as they are.
struct WorkHoursTimeline: View {
    @Binding var hours: WeekHours

    private static let first = 6 * 60, last = 22 * 60
    private static let names: CGFloat = 120
    /// The range being dragged: its day, as it was when the drag began.
    @State private var origin: [String]?

    private var days: [Int] {
        let f = Calendar.current.firstWeekday
        return (0..<7).map { ((f + $0 + 5) % 7) + 1 }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Color.clear.frame(width: Self.names, height: 0)
                GeometryReader { geo in
                    ForEach(Array(stride(from: 8, through: 20, by: 2)), id: \.self) { h in
                        Text(CalFormat.time(instantOf("2001-01-01T" + clock(h * 60), nil)))
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                            .position(x: x(h * 60, geo.size.width), y: geo.size.height / 2)
                    }
                }
                .frame(height: 14)
            }
            .accessibilityHidden(true)
            ForEach(days, id: \.self) { day($0) }
        }
    }

    private func day(_ iso: Int) -> some View {
        let key = String(iso)
        let ranges = hours[key] ?? []
        let name = Calendar.current.standaloneWeekdaySymbols[iso % 7].localizedCapitalized
        return HStack(spacing: 10) {
            // the name and the switch apart, so the switches stand in one column whatever the length of the name
            HStack(spacing: 4) {
                Text(verbatim: name).lineLimit(1).accessibilityHidden(true)
                Spacer(minLength: 0)
                Toggle(name, isOn: Binding(get: { !ranges.isEmpty }, set: { hours[key] = $0 ? [["09:00", "17:00"]] : nil }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            .frame(width: Self.names)
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06))
                    if ranges.isEmpty { Text("free").font(.caption).foregroundStyle(.secondary).padding(.leading, 8) }
                    ForEach(Array(ranges.enumerated()), id: \.offset) { i, r in
                        if r.count == 2 {
                            let a = x(minutes(r[0]), w), b = x(minutes(r[1]), w)
                            bar(key, i, r, width: max(14, b - a), track: w).offset(x: a)
                        }
                    }
                }
            }
            .frame(height: 30)
        }
    }

    private func bar(_ key: String, _ i: Int, _ r: [String], width: CGFloat, track: CGFloat) -> some View {
        Text(verbatim: "\(r[0]) – \(r[1])")
            .font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            .frame(width: width, height: 30)
            .background(Color.accentColor, in: .rect(cornerRadius: 6))
            .gesture(drag(key, i, track: track) { from, to, d in
                let shift = min(Self.last - to, max(Self.first - from, d))
                return (from + shift, to + shift)
            })
            .overlay(alignment: .leading) {
                handle.gesture(drag(key, i, track: track) { from, to, d in (min(to - 15, max(0, from + d)), to) })
            }
            .overlay(alignment: .trailing) {
                handle.gesture(drag(key, i, track: track) { from, to, d in (from, max(from + 15, min(23 * 60 + 45, to + d))) })
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Working Hours"))
            .accessibilityValue(Text(verbatim: "\(r[0]) – \(r[1])"))
            .accessibilityAdjustableAction { dir in
                set(key, i, minutes(r[0]), max(minutes(r[0]) + 15, minutes(r[1]) + (dir == .increment ? 15 : -15)))
            }
    }

    private var handle: some View {
        Capsule().fill(.white.opacity(0.7)).frame(width: 3, height: 14)
            .frame(width: 14, height: 30).contentShape(.rect)
    }

    private func drag(_ key: String, _ i: Int, track: CGFloat, _ change: @escaping (Int, Int, Int) -> (Int, Int)) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { v in
                guard let r = origin ?? hours[key].flatMap({ $0.indices.contains(i) ? $0[i] : nil }), r.count == 2, track > 0 else { return }
                origin = r
                let d = Int((v.translation.width / track * CGFloat(Self.last - Self.first) / 15).rounded()) * 15
                let (a, b) = change(minutes(r[0]), minutes(r[1]), d)
                set(key, i, a, b)
            }
            .onEnded { _ in origin = nil }
    }

    private func set(_ key: String, _ i: Int, _ from: Int, _ to: Int) {
        guard var rs = hours[key], rs.indices.contains(i), rs[i] != [clock(from), clock(to)] else { return }
        rs[i] = [clock(from), clock(to)]
        hours[key] = rs
    }

    private func x(_ m: Int, _ width: CGFloat) -> CGFloat {
        CGFloat(min(Self.last, max(Self.first, m)) - Self.first) / CGFloat(Self.last - Self.first) * width
    }

    private func minutes(_ s: String) -> Int {
        let p = s.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : 0
    }

    private func clock(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
}
