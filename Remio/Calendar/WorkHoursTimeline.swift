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

    #if os(macOS)
    /// Odd hours over the track, and a row for each day under a hairline (A2MacVolnyCas).
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: 40 + 10 + 28 + 10, height: 0)
                GeometryReader { geo in
                    ForEach(Array(stride(from: 7, through: 21, by: 2)), id: \.self) { h in
                        Text(CalFormat.time(instantOf("2001-01-01T" + clock(h * 60), nil)))
                            .font(.system(size: 11).monospacedDigit()).foregroundStyle(EK.muted).fixedSize()
                            .position(x: x(h * 60, geo.size.width), y: geo.size.height / 2)
                    }
                }
                .frame(height: 18)
            }
            .accessibilityHidden(true)
            ForEach(days, id: \.self) { d in
                Rectangle().fill(EK.line).frame(height: 0.5)
                macDay(d)
            }
        }
    }

    private func macDay(_ iso: Int) -> some View {
        let key = String(iso)
        let ranges = hours[key] ?? []
        let name = Calendar.current.standaloneWeekdaySymbols[iso % 7].localizedCapitalized
        return HStack(spacing: 10) {
            Toggle(name, isOn: Binding(get: { !ranges.isEmpty }, set: { hours[key] = $0 ? [["09:00", "17:00"]] : nil }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(EK.accent)
                .frame(width: 40, alignment: .leading)
            Text(verbatim: Calendar.current.shortStandaloneWeekdaySymbols[iso % 7].localizedCapitalized)
                .lineLimit(1).frame(width: 28, alignment: .leading).accessibilityHidden(true)
            track(key, ranges)
        }
        .frame(minHeight: 54)
    }
    #else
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
            track(key, ranges)
        }
    }
    #endif

    private static let height: CGFloat = platformMac ? 34 : 30
    private static let radius: CGFloat = platformMac ? 8 : 6

    private func track(_ key: String, _ ranges: [[String]]) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                #if os(macOS)
                ZStack(alignment: .leading) {
                    EK.fill
                    // a line every two hours
                    ForEach(0..<8, id: \.self) { i in Rectangle().fill(EK.line).frame(width: 1).offset(x: w * CGFloat(i) / 8) }
                }
                .clipShape(.rect(cornerRadius: Self.radius))
                if ranges.isEmpty { Text("free").foregroundStyle(EK.muted).padding(.leading, 12) }
                #else
                RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06))
                if ranges.isEmpty { Text("free").font(.caption).foregroundStyle(.secondary).padding(.leading, 8) }
                #endif
                ForEach(Array(ranges.enumerated()), id: \.offset) { i, r in
                    if r.count == 2 {
                        let a = x(minutes(r[0]), w), b = x(minutes(r[1]), w)
                        bar(key, i, r, width: max(14, b - a), track: w).offset(x: a)
                    }
                }
            }
        }
        .frame(height: Self.height)
    }

    private func bar(_ key: String, _ i: Int, _ r: [String], width: CGFloat, track: CGFloat) -> some View {
        Text(verbatim: barText(r))
            .font(platformMac ? .system(size: 12, weight: .semibold).monospacedDigit() : .caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            .frame(width: width, height: Self.height)
            .background(platformMac ? Color(hex: "#0066cc") : Color.accentColor, in: .rect(cornerRadius: Self.radius))
            .gesture(drag(key, i, track: track) { from, to, d in
                let shift = min(Self.last - to, max(Self.first - from, d))
                return (from + shift, to + shift)
            })
            .overlay(alignment: .leading) {
                handle(.leading).gesture(drag(key, i, track: track) { from, to, d in (min(to - 15, max(0, from + d)), to) })
            }
            .overlay(alignment: .trailing) {
                handle(.trailing).gesture(drag(key, i, track: track) { from, to, d in (from, max(from + 15, min(23 * 60 + 45, to + d))) })
            }
            .clipShape(.rect(cornerRadius: Self.radius))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Working Hours"))
            .accessibilityValue(Text(verbatim: "\(r[0]) – \(r[1])"))
            .accessibilityAdjustableAction { dir in
                set(key, i, minutes(r[0]), max(minutes(r[0]) + 15, minutes(r[1]) + (dir == .increment ? 15 : -15)))
            }
    }

    /// The end one drags: a dark strip at the edge on the Mac, a short white mark on touch.
    private func handle(_ edge: Alignment) -> some View {
        #if os(macOS)
        Color(hex: "#004a94").frame(width: 5)
            .frame(width: 14, height: Self.height, alignment: edge).contentShape(.rect)
        #else
        Capsule().fill(.white.opacity(0.7)).frame(width: 3, height: 14)
            .frame(width: 14, height: 30).contentShape(.rect)
        #endif
    }

    private func barText(_ r: [String]) -> String {
        guard platformMac else { return "\(r[0]) – \(r[1])" }
        return r.map { CalFormat.time(instantOf("2001-01-01T" + $0, nil)) }.joined(separator: " – ")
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
