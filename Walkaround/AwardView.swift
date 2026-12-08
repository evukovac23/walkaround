import SwiftUI

/// A medal in the style of an Activity award: a metal rim around an
/// enamel face with a symbol and the place's name.
struct Medal: View {
    let award: Award

    private var metal: [Color] {
        switch award.kind {
        case .neighbourhood:
            [Color(red: 0.62, green: 0.93, blue: 0.70), Color(red: 0.13, green: 0.55, blue: 0.33),
             Color(red: 0.80, green: 1.00, blue: 0.84), Color(red: 0.10, green: 0.45, blue: 0.27),
             Color(red: 0.62, green: 0.93, blue: 0.70)]
        case .city:
            [Color(red: 1.00, green: 0.90, blue: 0.55), Color(red: 0.72, green: 0.50, blue: 0.12),
             Color(red: 1.00, green: 0.96, blue: 0.75), Color(red: 0.60, green: 0.40, blue: 0.08),
             Color(red: 1.00, green: 0.90, blue: 0.55)]
        }
    }

    private var face: [Color] {
        switch award.kind {
        case .neighbourhood:
            [Color(red: 0.10, green: 0.35, blue: 0.22), Color(red: 0.03, green: 0.14, blue: 0.09)]
        case .city:
            [Color(red: 0.42, green: 0.27, blue: 0.05), Color(red: 0.17, green: 0.10, blue: 0.02)]
        }
    }

    private var symbol: String {
        award.kind == .city ? "building.2.fill" : "figure.walk"
    }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let isCity = award.kind == .city
            let shape = MedalShape(sides: isCity ? 8 : 0)
            ZStack {
                shape
                    .fill(AngularGradient(colors: metal, center: .center, angle: .degrees(-45)))
                shape
                    .strokeBorder(.white.opacity(0.5), lineWidth: size * 0.01)
                shape
                    .fill(LinearGradient(colors: face, startPoint: .top, endPoint: .bottom))
                    .padding(size * 0.08)
                    .shadow(color: .black.opacity(0.5), radius: size * 0.02, y: size * 0.01)
                shape
                    .strokeBorder(LinearGradient(colors: metal, startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: size * 0.018)
                    .padding(size * 0.12)

                VStack(spacing: size * 0.03) {
                    Image(systemName: symbol)
                        .font(.system(size: size * (isCity ? 0.26 : 0.3), weight: .bold))
                        .foregroundStyle(LinearGradient(colors: Array(metal.prefix(3)),
                                                        startPoint: .top, endPoint: .bottom))
                        .shadow(color: .black.opacity(0.4), radius: size * 0.01, y: size * 0.01)
                    Text(award.name.uppercased())
                        .font(.system(size: size * 0.085, weight: .heavy, design: .rounded))
                        .tracking(size * 0.004)
                        .foregroundStyle(LinearGradient(colors: Array(metal.prefix(3)),
                                                        startPoint: .top, endPoint: .bottom))
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        // The octagon's face narrows toward the bottom.
                        .padding(.horizontal, size * (isCity ? 0.28 : 0.2))
                }
                .offset(y: isCity ? -size * 0.01 : size * 0.02)

                // Shine across the top of the medal.
                shape
                    .fill(LinearGradient(colors: [.white.opacity(0.35), .clear],
                                         startPoint: .topLeading, endPoint: .center))
                    .allowsHitTesting(false)
            }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.35), radius: size * 0.05, y: size * 0.03)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("\(award.name) medal")
    }
}

/// A circle, or a regular polygon with rounded corners when `sides` is 3 or more.
struct MedalShape: InsettableShape {
    var sides: Int
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset)
        guard sides >= 3 else { return Path(ellipseIn: rect) }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let corner = radius * 0.12
        let points = (0..<sides).map { i -> CGPoint in
            let angle = (Double(i) + 0.5) / Double(sides) * 2 * .pi - .pi / 2
            return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }
        var path = Path()
        for i in 0..<sides {
            let previous = points[(i + sides - 1) % sides], point = points[i], next = points[(i + 1) % sides]
            let start = Self.point(from: point, toward: previous, distance: corner)
            let end = Self.point(from: point, toward: next, distance: corner)
            if i == 0 { path.move(to: start) } else { path.addLine(to: start) }
            path.addQuadCurve(to: end, control: point)
        }
        path.closeSubpath()
        return path
    }

    func inset(by amount: CGFloat) -> MedalShape {
        var shape = self
        shape.inset += amount
        return shape
    }

    private static func point(from a: CGPoint, toward b: CGPoint, distance: CGFloat) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max(1, (dx * dx + dy * dy).squareRoot())
        return CGPoint(x: a.x + dx / length * distance, y: a.y + dy / length * distance)
    }
}

/// Full-screen celebration of a completed neighbourhood or city. The
/// medal spins in and can be turned with a finger.
struct AwardPopup: View {
    let award: Award
    var onDone: () -> Void

    @State private var spin = -540.0
    @State private var scale = 0.2
    @State private var dragAngle = 0.0
    @State private var showsText = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.black.opacity(0.88))
                .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()
                Text(award.kind == .city ? "City complete" : "Neighbourhood complete")
                    .font(.subheadline.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(1.5)
                    .foregroundStyle(.white.opacity(0.7))
                    .opacity(showsText ? 1 : 0)

                Medal(award: award)
                    .frame(width: 250, height: 250)
                    .rotation3DEffect(.degrees(spin + dragAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
                    .scaleEffect(scale)
                    .gesture(
                        DragGesture()
                            .onChanged { dragAngle = $0.translation.width * 0.8 }
                            .onEnded { _ in
                                withAnimation(.spring(duration: 0.8, bounce: 0.4)) { dragAngle = 0 }
                            }
                    )

                VStack(spacing: 8) {
                    Text(award.name)
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                    Text(details)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.white)
                .opacity(showsText ? 1 : 0)
                .offset(y: showsText ? 0 : 20)

                Spacer()

                Button {
                    onDone()
                } label: {
                    Text("Done")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, 32)
                .opacity(showsText ? 1 : 0)
            }
            .padding(.vertical)
        }
        .sensoryFeedback(.success, trigger: showsText)
        .onAppear {
            withAnimation(.spring(duration: 1.6, bounce: 0.25)) {
                spin = 0
                scale = 1
            }
            withAnimation(.easeOut(duration: 0.5).delay(0.9)) {
                showsText = true
            }
        }
    }

    private var details: String {
        var parts: [String] = []
        if let city = award.city { parts.append(city) }
        parts.append(award.streetCount == 1 ? "1 street" : "\(award.streetCount) streets")
        parts.append(ProgressScreen.distance(award.length))
        return parts.joined(separator: " · ") + "\n" + award.date.formatted(date: .long, time: .omitted)
    }
}

#Preview("Neighbourhood") {
    AwardPopup(award: .preview(.neighbourhood)) {}
}

#Preview("City") {
    AwardPopup(award: .preview(.city)) {}
}

extension Award {
    static func preview(_ kind: Kind) -> Award {
        let neighbourhood = Neighbourhood(id: "Đurek@46.301,16.337", name: kind == .city ? "Varaždin" : "Đurek",
                                          city: kind == .city ? nil : "Varaždin",
                                          coordinate: Coordinate(lat: 46.3, lon: 16.34))
        let progress = NeighbourhoodProgress(neighbourhood: neighbourhood, streetCount: 34, completedStreetCount: 34,
                                             totalLength: 8_200, walkedLength: 8_000, isFullyDownloaded: true)
        if kind == .city {
            return Award(CityProgress(name: "Varaždin", neighbourhoods: [progress, progress]))
        }
        return Award(progress)
    }
}
