import AVKit
import SwiftUI
import UIKit

struct CommunityFeedCardView: View {
    let card: CommunityFeedCardModel
    let videoCoordinator: FeedVideoCoordinator
    let autoplay: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                media
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Text(card.contentType.label)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(ReferenceDesign.ink, in: Capsule())
                        if let duration = card.duration {
                            Text(duration)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(ReferenceDesign.secondary)
                        }
                        Spacer()
                    }

                    Text(card.title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ReferenceDesign.ink)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)

                    if !card.summary.isEmpty {
                        Text(card.summary)
                            .font(.system(size: 12))
                            .foregroundStyle(ReferenceDesign.secondary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                    }

                    if !card.tags.isEmpty {
                        Text(card.tags.prefix(3).map { "#\($0)" }.joined(separator: "  "))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ReferenceDesign.limeDark)
                            .lineLimit(2)
                    }

                    HStack(spacing: 8) {
                        authorAvatar(card.author, size: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(card.author)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(ReferenceDesign.ink)
                                    .lineLimit(1)
                                if card.verified {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(ReferenceDesign.limeDark)
                                }
                            }
                            Text(card.locationName ?? card.sourceBadge)
                                .font(.system(size: 10))
                                .foregroundStyle(ReferenceDesign.tertiary)
                                .lineLimit(1)
                        }
                        Spacer()
                        HStack(spacing: 4) {
                            Image(systemName: card.liked ? "heart.fill" : "heart")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(card.liked ? .red : ReferenceDesign.tertiary)
                            Text("\(card.likeCount)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ReferenceDesign.secondary)
                        }
                    }
                }
                .padding(12)
            }
            .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(ReferenceDesign.line, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("kwils.community.card.\(card.id.uuidString.lowercased())")
        .accessibilityLabel("\(card.title)，\(card.author)，\(card.likeCount) 次点赞")
        .onAppear {
            Task {
                await CommunityTelemetryClient.shared.record(
                    .postImpression,
                    postID: card.id,
                    context: ["surface": "community_feed"],
                    deduplicationKey: "impression:\(card.id.uuidString)"
                )
            }
        }
    }

    @ViewBuilder
    private var media: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if autoplay, let url = card.playbackURL {
                    FeedCardVideoView(
                        postID: card.id,
                        thumbnailURL: card.mediaURL,
                        playbackURL: url,
                        coordinator: videoCoordinator,
                        aspectRatio: card.aspectRatio
                    )
                } else if let url = card.mediaURL {
                    CommunityRemoteImage(url: url, variant: .thumbnail) {
                        mediaPlaceholder
                    } failure: {
                        mediaPlaceholder
                    }
                } else {
                    mediaPlaceholder
                }
            }
            .aspectRatio(card.aspectRatio, contentMode: .fit)
            .clipped()

            Text(card.sourceBadge)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(ReferenceDesign.lime, in: Capsule())
                .padding(10)
        }
    }

    private var mediaPlaceholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0xEEF4E2), Color(hex: 0xD7E4BF)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: iconName(for: card.contentType))
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(ReferenceDesign.limeDark)
                Spacer()
                Text(card.summary)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(4)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func iconName(for type: CommunityContentType) -> String {
        switch type {
        case .video, .highlight:
            return "play.rectangle.fill"
        case .images:
            return "photo.on.rectangle"
        case .training:
            return "figure.badminton"
        case .equipmentReview:
            return "bag.fill"
        case .match:
            return "trophy.fill"
        case .article:
            return "doc.text.image.fill"
        }
    }
}

struct FeedCardVideoView: View {
    let postID: UUID
    let thumbnailURL: URL?
    let playbackURL: URL
    let coordinator: FeedVideoCoordinator
    let aspectRatio: CGFloat

    var body: some View {
        ZStack {
            if let thumbnailURL {
                CommunityRemoteImage(url: thumbnailURL, variant: .thumbnail) {
                    videoFallback
                } failure: {
                    videoFallback
                }
            } else {
                videoFallback
            }

            if let player = coordinator.player(for: postID) {
                CommunityPlayerLayerView(player: player)
                    .disabled(true)
                    .onAppear {
                        coordinator.activate(postID: postID, url: playbackURL)
                    }
                    .onDisappear {
                        coordinator.deactivate(postID: postID)
                    }
            }
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
    }

    private var videoFallback: some View {
        ZStack {
            ReferenceDesign.line
            Image(systemName: "play.circle.fill")
                .font(.system(size: 34))
                .foregroundStyle(.white.opacity(0.92))
                .shadow(radius: 16)
        }
    }
}

struct CommunityPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> CommunityPlayerView {
        let view = CommunityPlayerView()
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: CommunityPlayerView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
    }

    static func dismantleUIView(_ view: CommunityPlayerView, coordinator: Void) {
        view.playerLayer.player = nil
    }
}

final class CommunityPlayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}


struct CommunityRemoteImage<Placeholder: View, Failure: View>: View {
    let url: URL?
    let variant: ImagePipeline.Variant
    let contentMode: ContentMode
    @ViewBuilder let placeholder: () -> Placeholder
    @ViewBuilder let failure: () -> Failure

    @State private var image: UIImage?
    @State private var didFail = false
    @State private var task: Task<Void, Never>?

    init(
        url: URL?,
        variant: ImagePipeline.Variant,
        contentMode: ContentMode = .fill,
        @ViewBuilder placeholder: @escaping () -> Placeholder,
        @ViewBuilder failure: @escaping () -> Failure
    ) {
        self.url = url
        self.variant = variant
        self.contentMode = contentMode
        self.placeholder = placeholder
        self.failure = failure
    }

    var body: some View {
        Group {
            if let image {
                if contentMode == .fit {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            } else if didFail {
                failure()
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            load()
        }
        .onDisappear {
            task?.cancel()
            task = nil
        }
    }

    private func load() {
        guard let url else { return }
        task?.cancel()
        didFail = false
        task = Task {
            do {
                let loaded = try await ImagePipeline.shared.image(for: url, variant: variant)
                guard !Task.isCancelled else { return }
                image = loaded
            } catch {
                guard !Task.isCancelled else { return }
                didFail = true
            }
        }
    }
}

struct MasonryColumnAllocator {
    static func allocate<Item>(
        _ items: [Item],
        columns: Int,
        spacing: CGFloat,
        estimatedHeight: (Item) -> CGFloat
    ) -> [[Item]] {
        let columnCount = max(1, columns)
        var result = Array(repeating: [Item](), count: columnCount)
        var heights = Array(repeating: CGFloat.zero, count: columnCount)

        for item in items {
            let target = heights.indices.min(by: { heights[$0] < heights[$1] }) ?? 0
            result[target].append(item)
            heights[target] += max(0, estimatedHeight(item)) + spacing
        }
        return result
    }
}

struct MasonryLayout: Layout {
    let columns: Int
    let spacing: CGFloat

    struct Cache {
        var frames: [CGRect] = []
        var size: CGSize = .zero
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews, proposal: ProposedViewSize) {
        let width = proposal.width ?? 0
        let safeColumns = max(1, columns)
        let columnWidth = max(0, (width - CGFloat(safeColumns - 1) * spacing) / CGFloat(safeColumns))
        var columnHeights = Array(repeating: CGFloat.zero, count: safeColumns)
        var frames: [CGRect] = Array(repeating: .zero, count: subviews.count)

        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.init(width: columnWidth, height: nil))
            let targetColumn = columnHeights.enumerated().min(by: { $0.element < $1.element })?.offset ?? 0
            let x = CGFloat(targetColumn) * (columnWidth + spacing)
            let y = columnHeights[targetColumn]
            frames[index] = CGRect(x: x, y: y, width: columnWidth, height: size.height)
            columnHeights[targetColumn] = y + size.height + spacing
        }

        cache.frames = frames
        cache.size = CGSize(width: width, height: max(0, (columnHeights.max() ?? 0) - spacing))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        updateCache(&cache, subviews: subviews, proposal: proposal)
        return cache.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        updateCache(&cache, subviews: subviews, proposal: .init(width: bounds.width, height: proposal.height))
        for index in subviews.indices {
            let frame = cache.frames[index]
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: .init(width: frame.width, height: frame.height)
            )
        }
    }
}

struct CommunityViewportFramePreferenceKey: PreferenceKey {
    static var defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

struct CommunityCardFramePreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]

    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

func authorAvatar(_ name: String, size: CGFloat) -> some View {
    Circle()
        .fill(ReferenceDesign.ink)
        .frame(width: size, height: size)
        .overlay {
            Text(String(name.prefix(1)))
                .font(.system(size: max(9, size * 0.34), weight: .bold))
                .foregroundStyle(.white)
        }
}
