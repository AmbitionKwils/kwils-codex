import CoreLocation
import MapKit
import SwiftUI

@MainActor
struct ReferenceArenaView: View {
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) private var media
    @State private var model: ArenaViewModel
    @State private var captureFlow: ArenaCaptureFlowModel
    let openRoute: (AppRoute) -> Void
    @Binding private var requestedRoute: AppRoute?
    @State private var showFilters = false
    @State private var showCityPicker = false
    @State private var showMap = true
    @State private var showVenueDetail = false
    @State private var showCurrentBooking = false
    @State private var selectedVenue: ArenaVenue?
    @State private var demoLevelSelfAssessment: Int?
    @AppStorage("kwils.arena.localLevelSelfAssessment") private var localLevelSelfAssessment: Int?

    init(
        model: ArenaViewModel? = nil,
        captureFlow: ArenaCaptureFlowModel? = nil,
        openRoute: @escaping (AppRoute) -> Void = { _ in },
        requestedRoute: Binding<AppRoute?> = .constant(nil)
    ) {
        _model = State(initialValue: model ?? ArenaViewModel())
        _captureFlow = State(initialValue: captureFlow ?? ArenaCaptureFlowModel())
        self.openRoute = openRoute
        _requestedRoute = requestedRoute
    }

    var body: some View {
        Group {
            if model.showsComingSoonState {
                comingSoonContent
            } else {
                demoArenaContent
            }
        }
        .navigationBarHidden(true)
        .task(id: store.authState) {
            let user = ArenaUser(authState: store.authState)
            captureFlow.updateCurrentUser(user)
            await model.updateCurrentUser(user)
            await model.loadIfNeeded()
            applyRequestedRouteIfNeeded()
        }
        .onChange(of: requestedRoute) { _, _ in applyRequestedRouteIfNeeded() }
        .onChange(of: captureFlow.notice) { _, notice in
            guard let notice else { return }
            store.notice = notice
            captureFlow.notice = nil
        }
    }

    private var demoArenaContent: some View {
        @Bindable var model = model

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                header
                topBar
                sourceSummary
                if showMap {
                    mapSection
                }
                if captureFlow.currentBooking != nil {
                    bookingCaptureSection
                }
                nearbyVenuesSection
                matchSection
                eventSection
                localSportsSection
            }
            .padding(.horizontal, 15)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .overlay(alignment: .top) {
            Color.white
                .frame(height: 72)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
        .background(Color.white)
        .sheet(isPresented: $showFilters) {
            ArenaFilterSheet(
                venueFilters: $model.searchState.venueFilters,
                matchFilters: $model.searchState.matchFilters,
                levelSelfAssessment: $demoLevelSelfAssessment
            )
        }
        .sheet(isPresented: $showCityPicker) {
            ArenaCityPickerSheet(
                cities: model.availableCities,
                selectedCityID: model.selectedCity.id
            ) { city in
                Task { await model.selectCity(city) }
            }
        }
        .fullScreenCover(isPresented: $showVenueDetail) {
            if let selectedVenue {
                ArenaVenueDetailView(
                    venue: selectedVenue,
                    captureFlow: captureFlow,
                    openRoute: openRoute
                )
            }
        }
        .sheet(isPresented: $showCurrentBooking) {
            if let venue = captureFlow.currentVenue(in: model.venues) {
                ArenaBookingRequestView(
                    venue: venue,
                    model: captureFlow,
                    openRoute: openRoute
                )
            }
        }
        .onChange(of: model.searchState.venueFilters) { _, _ in
            model.scheduleSearch()
        }
        .onChange(of: model.searchState.matchFilters) { _, _ in
            model.scheduleSearch()
        }
    }

    private var localLevelRecommendationCard: some View {
        let candidates = ProfileCareerInputCollector.collectCandidates(
            recordings: store.recordings,
            assets: media.assets
        )
        return ReferenceCard {
            ArenaLevelMatchingSection(
                selfAssessment: $localLevelSelfAssessment,
                source: .local(candidates)
            )
            .padding(16)
        }
    }

    private var comingSoonContent: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 12) {
                    Text("Arena")
                        .font(.largeTitle.weight(.black))
                        .italic()
                        .foregroundStyle(ReferenceDesign.ink)
                    Spacer()
                    Text("即将开放")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ReferenceDesign.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(ReferenceDesign.lime.opacity(0.35), in: Capsule())
                }

                localLevelRecommendationCard

                ReferenceCard(radius: ReferenceDesign.cardRadius) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Image(systemName: "sportscourt.fill")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(ReferenceDesign.limeDark)
                                .frame(width: 44, height: 44)
                                .background(ReferenceDesign.lime.opacity(0.22), in: Circle())
                            VStack(alignment: .leading, spacing: 4) {
                                Text("场馆与约球即将开放")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(ReferenceDesign.ink)
                                Text("暂不展示模拟场馆、价格或空场")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(ReferenceDesign.secondary)
                            }
                        }
                        Text("真实场馆、价格、空场时段与约球服务尚未接通。正式版已关闭演示数据与模拟签到流程，避免误导出行。")
                            .font(.subheadline)
                            .foregroundStyle(ReferenceDesign.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                ReferenceCard(radius: ReferenceDesign.cardRadius) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("开放后你可以做什么")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(ReferenceDesign.ink)
                        comingSoonFeatureRow(
                            icon: "mappin.and.ellipse",
                            title: "找场地",
                            detail: "查看附近真实羽毛球场馆、地板材质、灯光条件与实时空场，标注支持固定机位录像的场馆。"
                        )
                        comingSoonFeatureRow(
                            icon: "person.2.fill",
                            title: "约球友",
                            detail: "开放后可按水平、单双打、时间和距离筛选球局。"
                        )
                        comingSoonFeatureRow(
                            icon: "trophy.fill",
                            title: "球局与赛事",
                            detail: "查看本地小型赛事分组与赛程，比分直接同步录像记分。"
                        )
                        comingSoonFeatureRow(
                            icon: "video.badge.checkmark",
                            title: "签到即开录",
                            detail: "到场完成真实签到后，自动关联场馆、场地号与对阵信息并进入录像。"
                        )
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                ReferenceCard(radius: ReferenceDesign.cardRadius) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("当前可用")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(ReferenceDesign.ink)
                        Text("现在暂不产生预约、扣费或签到记录。你可以直接用手机录像、记分和回放复盘。")
                            .font(.subheadline)
                            .foregroundStyle(ReferenceDesign.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            let context = CaptureContext(
                                sessionIntent: .freeRecording,
                                sportType: .badminton,
                                venueId: nil,
                                courtId: nil,
                                matchId: nil,
                                bookingId: nil,
                                requestedCameraMode: .record,
                                devicePreference: .phone,
                                source: .record
                            )
                            openRoute(.record(context: context))
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "video.fill")
                                Text("用手机开始录像")
                            }
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(ReferenceDesign.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("kwils.arena.comingsoon.record")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 15)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(ReferenceDesign.canvas)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kwils.arena.comingsoon")
    }

    private func comingSoonFeatureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ReferenceDesign.ink)
                .frame(width: 32, height: 32)
                .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReferenceDesign.ink)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(ReferenceDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func applyRequestedRouteIfNeeded() {
        guard let route = requestedRoute, let id = route.resourceId else { return }
        defer { requestedRoute = nil }
        if model.showsComingSoonState {
            store.notice = "场馆与约球服务即将开放，暂无法查看该内容。"
            return
        }
        switch route.destination {
        case .venue:
            guard let venue = model.venues.first(where: { $0.id == id }) else {
                store.notice = "未找到这个场馆，可能已下线。"
                return
            }
            openVenue(venue)
        case .match:
            guard let match = model.matches.first(where: { $0.id == id }) else {
                store.notice = "未找到这个球局，可能已结束。"
                return
            }
            model.searchState.query = match.name
            model.scheduleSearch()
            store.notice = "已定位到球局：\(match.name)"
        default:
            break
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Text("Arena")
                    .font(.system(size: 34, weight: .black))
                    .italic()
                    .foregroundStyle(ReferenceDesign.ink)
                Spacer()
                Button {
                    showCityPicker = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: model.locationMode == .current ? "location.fill" : "mappin.circle.fill")
                        Text(model.selectedCity.name)
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(ReferenceDesign.canvas, in: Capsule())
                    .overlay { Capsule().stroke(ReferenceDesign.line) }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.arena.city")
            }

            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(ReferenceDesign.secondary)
                    TextField("搜索球场、球局、赛事、约球", text: $model.searchState.query)
                        .font(.system(size: 12))
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .onSubmit {
                            Task { await model.searchCurrentArea() }
                        }
                }
                .padding(.horizontal, 12)
                .frame(height: 42)
                .background(ReferenceDesign.canvas, in: Capsule())
                .overlay { Capsule().stroke(ReferenceDesign.line) }
                .onChange(of: model.searchState.query) { _, _ in
                    model.scheduleSearch()
                }

                Button {
                    showMap.toggle()
                } label: {
                    toolbarLabel("地图", systemImage: showMap ? "map.fill" : "map")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.arena.map")

                Button {
                    showFilters = true
                } label: {
                    toolbarLabel("筛选", systemImage: "line.3.horizontal.decrease.circle")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.arena.filters")
            }
        }
    }

    private func toolbarLabel(_ title: String, systemImage: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
            Text(title)
                .font(.system(size: 10, weight: .bold))
        }
        .foregroundStyle(ReferenceDesign.ink)
        .frame(width: 56, height: 42)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(ReferenceDesign.line)
        }
    }

    private func openVenue(_ venue: ArenaVenue) {
        model.selectVenue(venue)
        selectedVenue = venue
        showVenueDetail = true
    }

    private var bookingCaptureSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ReferenceSectionHeader(title: "Upcoming Capture", action: nil)
            Button {
                showCurrentBooking = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: captureFlow.bookingPageState.iconName)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(ReferenceDesign.limeDark)
                        .frame(width: 38, height: 38)
                        .background(ReferenceDesign.lime.opacity(0.18), in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(captureFlow.bookingPageState.title)
                            .font(.system(size: 13, weight: .black))
                            .foregroundStyle(ReferenceDesign.ink)
                        Text(captureFlow.bookingSummary)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(ReferenceDesign.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(ReferenceDesign.secondary)
                }
                .padding(12)
                .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.arena.booking.current")
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                Task {
                    let message = await model.useCurrentLocation()
                    if let message {
                        store.notice = message
                    }
                }
            } label: {
                HStack(alignment: .center, spacing: 9) {
                    Circle()
                        .fill(ReferenceDesign.lime.opacity(0.22))
                        .frame(width: 34, height: 34)
                        .overlay {
                            Image(systemName: model.locationMode == .current ? "location.fill" : "location")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(ReferenceDesign.limeDark)
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前位置")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(ReferenceDesign.tertiary)
                        Text(model.locationHeadline)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(ReferenceDesign.ink)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "location.north.line.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ReferenceDesign.ink)
                }
                .padding(12)
            }
            .buttonStyle(.plain)
            .background(.white, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(ReferenceDesign.line)
            }

            Button {
                showCityPicker = true
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text("手动城市")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ReferenceDesign.tertiary)
                    Text(model.selectedCity.shortName)
                        .font(.system(size: 15, weight: .black))
                        .foregroundStyle(ReferenceDesign.ink)
                    Text(model.locationMode == .manual ? "拒绝定位后仍可继续使用" : "切换列表与地图范围")
                        .font(.system(size: 9))
                        .foregroundStyle(ReferenceDesign.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .buttonStyle(.plain)
            .background(.white, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(ReferenceDesign.line)
            }
        }
    }

    private var sourceSummary: some View {
        ReferenceCard(radius: 15) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    ReferencePill(
                        text: "Arena V2",
                        foreground: ReferenceDesign.ink,
                        background: ReferenceDesign.lime.opacity(0.7)
                    )
                    ReferencePill(
                        text: model.sourceLabel,
                        foreground: ReferenceDesign.secondary,
                        background: ReferenceDesign.canvas
                    )
                    Spacer()
                    Text("附近、场馆、球局、赛事")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(ReferenceDesign.secondary)
                }
                HStack(spacing: 10) {
                    metricCard(title: "找球场", value: "\(model.filteredVenues.count)", detail: "Nearby Venues")
                    metricCard(title: "找球局", value: "\(model.filteredMatches.count)", detail: "服务确认加入")
                    metricCard(title: "附近运动", value: "\(model.localSportsCount)", detail: "Local Sports")
                }
            }
            .padding(12)
        }
    }

    private func metricCard(title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(ReferenceDesign.tertiary)
            Text(value)
                .font(.system(size: 22, weight: .black, design: .rounded))
                .foregroundStyle(ReferenceDesign.ink)
            Text(detail)
                .font(.system(size: 9))
                .foregroundStyle(ReferenceDesign.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var mapSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ReferenceSectionHeader(title: "地图", action: "切换城市", onAction: {
                showCityPicker = true
            })
            ReferenceCard(radius: 15) {
                VStack(alignment: .leading, spacing: 10) {
                    ArenaMapView(
                        searchState: $model.searchState,
                        venues: model.filteredVenues,
                        userCoordinate: model.userCoordinate,
                        cityName: model.selectedCity.name,
                        onSelectVenue: { venue in
                            openVenue(venue)
                        },
                        onSearchRegion: {
                            Task { await model.searchPendingMapRegion() }
                        }
                    )
                    .frame(height: 210)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                    HStack(spacing: 10) {
                        legend(color: ReferenceDesign.limeDark, text: "支持 Kwils 录像设备")
                        legend(color: .black, text: "普通场馆")
                        if model.userCoordinate != nil {
                            legend(color: Color(hex: 0x2563EB), text: "当前位置")
                        }
                    }
                }
                .padding(12)
            }
        }
    }

    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(text)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(ReferenceDesign.secondary)
        }
    }

    private var nearbyVenuesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ReferenceSectionHeader(title: "Nearby Venues", action: "查看全部")
            if model.filteredVenues.isEmpty {
                emptyState("当前筛选下没有场馆", "调整距离、价格或切换城市后重试。")
            } else {
                ForEach(model.filteredVenues) { venue in
                    venueCard(venue) {
                        openVenue(venue)
                    }
                }
            }
        }
    }

    private func venueCard(_ venue: ArenaVenue, onDetail: @escaping () -> Void) -> some View {
        ReferenceCard(radius: 15) {
            HStack(spacing: 12) {
                ReferenceAssetImage(name: venue.imageName, height: 122, radius: 13)
                    .frame(width: 150, height: 122)
                    .clipped()
                    .accessibilityElement()
                    .accessibilityLabel("\(venue.name) 场馆图片")
                    .accessibilityIdentifier("kwils.arena.venue.image.\(venue.id.uuidString)")
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(venue.name)
                                .font(.system(size: 15, weight: .black))
                                .foregroundStyle(ReferenceDesign.ink)
                                .lineLimit(2)
                            Text(venue.addressLine)
                                .font(.system(size: 9))
                                .foregroundStyle(ReferenceDesign.secondary)
                                .lineLimit(1)
                            Button(action: onDetail) {
                                Text("查看详情")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(ReferenceDesign.ink)
                                    .padding(.horizontal, 10)
                                    .frame(height: 26)
                                    .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .accessibilityIdentifier("kwils.arena.venue.detail.\(venue.id.uuidString)")
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                        Text(venue.distanceText)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(ReferenceDesign.secondary)
                    }

                    HStack(spacing: 8) {
                        Text(venue.priceText)
                            .font(.system(size: 20, weight: .black, design: .rounded))
                            .foregroundStyle(ReferenceDesign.limeDark)
                        Text("/小时起")
                            .font(.system(size: 9))
                            .foregroundStyle(ReferenceDesign.secondary)
                        Spacer()
                        Label(venue.ratingText, systemImage: "star.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(ReferenceDesign.ink)
                    }

                    HStack(spacing: 6) {
                        statusChip(venue.isOpenNow ? "营业中" : "已打烊", tone: venue.isOpenNow ? ReferenceDesign.limeDark : ReferenceDesign.secondary)
                        if venue.kwilsSupported {
                            statusChip("Kwils Capture", tone: ReferenceDesign.ink)
                        }
                        Text(venue.hoursText)
                            .font(.system(size: 9))
                            .foregroundStyle(ReferenceDesign.secondary)
                    }

                    Text(venue.facilitiesText)
                        .font(.system(size: 9))
                        .foregroundStyle(ReferenceDesign.secondary)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        Text(venue.skillLevelText)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(ReferenceDesign.secondary)
                        Spacer()
                        Button {
                            onDetail()
                        } label: {
                            Text(venue.bookingCTA)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(venue.bookingConnected ? ReferenceDesign.ink : ReferenceDesign.secondary)
                                .padding(.horizontal, 14)
                                .frame(height: 34)
                                .background(
                                    venue.bookingConnected ? ReferenceDesign.lime : ReferenceDesign.canvas,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kwils.arena.venue.\(venue.id.uuidString)")
    }

    private var matchSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ReferenceSectionHeader(title: "Match", action: "查看全部")
            if model.filteredMatches.isEmpty {
                emptyState("当前没有可展示球局", "切换城市或放宽筛选后再看。")
            } else {
                ForEach(model.filteredMatches) { match in
                    matchCard(match)
                }
            }
        }
    }

    private func matchCard(_ match: ArenaMatch) -> some View {
        ReferenceCard(radius: 15) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            ReferencePill(
                                text: match.timeText,
                                foreground: ReferenceDesign.limeDark,
                                background: ReferenceDesign.lime.opacity(0.18)
                            )
                            statusChip(match.status.rawValue, tone: match.status.tone)
                            if model.isJoining(match.id) {
                                statusChip("loading", tone: ReferenceDesign.secondary)
                            }
                            if match.userJoined {
                                statusChip("joined", tone: ReferenceDesign.ink)
                            }
                        }
                        Text(match.name)
                            .font(.system(size: 16, weight: .black))
                            .foregroundStyle(ReferenceDesign.ink)
                        Text("\(match.venueName) · \(match.courtName)")
                            .font(.system(size: 10))
                            .foregroundStyle(ReferenceDesign.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 6) {
                        Text(match.level)
                            .font(.system(size: 13, weight: .black))
                            .foregroundStyle(ReferenceDesign.ink)
                        Text(match.feeText)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(ReferenceDesign.secondary)
                    }
                }

                HStack(spacing: 12) {
                    matchMetric(title: "人数", value: "\(match.joinedCount)/\(match.capacity)")
                    matchMetric(title: "缺几人", value: "\(match.missingCount)")
                    matchMetric(title: "发起人", value: match.hostName)
                }

                HStack(spacing: 6) {
                    Text("参与成员")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ReferenceDesign.tertiary)
                    memberStrip(names: match.memberNames)
                }

                HStack(spacing: 8) {
                    if let venue = model.venue(for: match.venueID), venue.kwilsSupported {
                        statusChip("支持 Kwils 录像设备", tone: ReferenceDesign.limeDark)
                        if let session = captureFlow.currentSessionReference,
                           session.context.matchId == match.id
                        {
                            Button("本场录像") {
                                openRoute(.sessionDetail(id: session.recordingId))
                            }
                            .font(.system(size: 10, weight: .bold))
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("kwils.arena.match.session.\(match.id.uuidString)")
                        } else if match.userJoined,
                                  captureFlow.currentBooking == nil,
                                  let courtID = venue.captureCapability?.supportedCourtIds.first
                        {
                            Button("本场 Capture") {
                                Task {
                                    await captureFlow.createPreviewBooking(
                                        venue: venue,
                                        courtID: courtID,
                                        matchID: match.id
                                    )
                                    selectedVenue = venue
                                    showVenueDetail = true
                                }
                            }
                            .font(.system(size: 10, weight: .bold))
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("kwils.arena.match.capture.\(match.id.uuidString)")
                        }
                    }
                    Spacer()
                    Button {
                        guard store.isAuthenticated else {
                            store.requestAuthentication("登录后即可加入球局。")
                            return
                        }
                        Task {
                            let message = await model.join(matchID: match.id)
                            if let message {
                                store.notice = message
                            }
                        }
                    } label: {
                        Text(model.joinButtonTitle(for: match))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(model.joinButtonForeground(for: match))
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                            .background(
                                model.joinButtonBackground(for: match),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.canJoin(match) || model.isJoining(match.id))
                    .accessibilityLabel(model.joinButtonTitle(for: match))
                    .accessibilityIdentifier("kwils.arena.match.join.\(match.id.uuidString)")
                }
            }
            .padding(12)
        }
    }

    private func matchMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(ReferenceDesign.tertiary)
            Text(value)
                .font(.system(size: 12, weight: .black))
                .foregroundStyle(ReferenceDesign.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func memberStrip(names: [String]) -> some View {
        HStack(spacing: -6) {
            ForEach(names.prefix(5), id: \.self) { name in
                Circle()
                    .fill(ReferenceDesign.ink)
                    .frame(width: 26, height: 26)
                    .overlay {
                        Text(String(name.prefix(1)))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .overlay {
                        Circle().stroke(.white, lineWidth: 1.3)
                    }
            }
        }
    }

    private var eventSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ReferenceSectionHeader(title: "赛事", action: "查看全部")
            if model.filteredEvents.isEmpty {
                emptyState("当前没有赛事活动", "换一个城市看看近期比赛。")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(model.filteredEvents) { event in
                            eventCard(event)
                        }
                    }
                }
            }
        }
    }

    private func eventCard(_ event: ArenaEvent) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ReferenceAssetImage(name: event.imageName, height: 84, radius: 11)
                .frame(width: 160, height: 84)
                .clipped()
                .accessibilityElement()
                .accessibilityLabel("\(event.name) 赛事封面")
                .accessibilityIdentifier("kwils.arena.event.image.\(event.id.uuidString)")
            Text(event.name)
                .font(.system(size: 12, weight: .black))
                .foregroundStyle(ReferenceDesign.ink)
                .lineLimit(2)
                .frame(height: 30, alignment: .topLeading)
            Text(event.dateText)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(ReferenceDesign.limeDark)
            Text(event.venueName)
                .font(.system(size: 9))
                .foregroundStyle(ReferenceDesign.secondary)
                .lineLimit(1)
            if let capability = event.captureCapability {
                eventCaptureChip(capability.label)
            }
            Spacer(minLength: 0)
            HStack {
                Text("\(event.registrationCount) 人报名")
                    .font(.system(size: 9))
                    .foregroundStyle(ReferenceDesign.secondary)
                Spacer()
                statusChip(event.registrationStatus.label, tone: event.registrationStatus.tone)
            }
        }
        .frame(width: 160, height: 222, alignment: .topLeading)
        .padding(8)
        .frame(width: 176, height: 238, alignment: .topLeading)
        .clipped()
        .background(.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(ReferenceDesign.line)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kwils.arena.event.\(event.id.uuidString)")
    }

    private func eventCaptureChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(ReferenceDesign.ink)
            .lineLimit(2)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .padding(.horizontal, 8)
            .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var localSportsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ReferenceSectionHeader(title: "附近运动", action: "刷新") {
                Task { await model.searchCurrentArea() }
            }
            ReferenceCard(radius: 15) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        metricCard(title: "可加入", value: "\(model.availableMatchCount)", detail: "open / almostFull")
                        metricCard(title: "Kwils Capture", value: "\(model.kwilsSupportedVenueCount)", detail: "已部署字段")
                    }
                    Text(model.localSportsSummary)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ReferenceDesign.secondary)
                }
                .padding(12)
            }
        }
    }

    private func emptyState(_ title: String, _ message: String) -> some View {
        ReferenceCard(radius: 15) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 15, weight: .black))
                    .foregroundStyle(ReferenceDesign.ink)
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(ReferenceDesign.secondary)
            }
            .padding(14)
        }
    }

    private func statusChip(_ text: String, tone: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(tone)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(tone.opacity(0.12), in: Capsule())
    }
}

private struct ArenaMapView: View {
    @Binding var searchState: ArenaSearchState
    let venues: [ArenaVenue]
    let userCoordinate: ArenaCoordinate?
    let cityName: String
    let onSelectVenue: (ArenaVenue) -> Void
    let onSearchRegion: () -> Void

    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var mapDebounceTask: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Map(position: $cameraPosition, interactionModes: [.pan, .zoom]) {
                if let userCoordinate {
                    Marker("User Location", systemImage: "location.fill", coordinate: userCoordinate.clCoordinate)
                        .tint(Color(hex: 0x2563EB))
                }

                ForEach(venues) { venue in
                    Marker(venue.name, coordinate: venue.coordinate.clCoordinate)
                        .tint(markerTint(for: venue))
                }
            }
            .onAppear {
                cameraPosition = .region(searchState.region)
            }
            .onMapCameraChange(frequency: .continuous) { context in
                let region = context.region
                mapDebounceTask?.cancel()
                mapDebounceTask = Task {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        searchState.pendingRegion = region
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                Text(cityName)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.76), in: Capsule())
                    .padding(10)
            }
            .overlay(alignment: .bottom) {
                if searchState.hasPendingMapSearch {
                    Button {
                        onSearchRegion()
                    } label: {
                        Text("搜索此区域")
                            .font(.system(size: 12, weight: .black))
                            .foregroundStyle(ReferenceDesign.ink)
                            .padding(.horizontal, 16)
                            .frame(height: 38)
                            .background(ReferenceDesign.lime, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 12)
                    .accessibilityIdentifier("kwils.arena.search.region")
                }
            }

            VStack(spacing: 8) {
                ForEach(venues.prefix(3)) { venue in
                    Button {
                        searchState.selectedVenueID = venue.id
                        onSelectVenue(venue)
                    } label: {
                        Text(String(venue.name.prefix(2)))
                            .font(.system(size: 10, weight: .black))
                            .foregroundStyle(markerTint(for: venue))
                            .frame(width: 44, height: 44)
                            .background(.white, in: Circle())
                            .overlay { Circle().stroke(markerTint(for: venue), lineWidth: 1.4) }
                    }
                    .buttonStyle(.plain)
                    .contentShape(Circle())
                    .accessibilityIdentifier("kwils.arena.map.venue.\(venue.id.uuidString)")
                }
            }
            .padding(10)
            .zIndex(1)
        }
    }

    private func markerTint(for venue: ArenaVenue) -> Color {
        if searchState.selectedVenueID == venue.id {
            return ReferenceDesign.limeDark
        }
        return venue.kwilsSupported ? ReferenceDesign.limeDark : .black
    }
}

private struct ArenaVenueDetailView: View {
    let venue: ArenaVenue
    let captureFlow: ArenaCaptureFlowModel
    let openRoute: (AppRoute) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showBookingFlow = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                gallery
                titleBlock
                courtList
                captureBlock
                locationBlock
                ctaBlock
            }
            .padding(16)
            .padding(.bottom, 20)
        }
        .background(Color.white)
        .overlay(alignment: .topTrailing) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .black))
                    .foregroundStyle(ReferenceDesign.ink)
                    .frame(width: 36, height: 36)
                    .background(.white, in: Circle())
                    .overlay { Circle().stroke(ReferenceDesign.line) }
            }
            .buttonStyle(.plain)
            .padding(16)
            .accessibilityIdentifier("kwils.arena.venue.detail.close")
        }
        .presentationDetents([.large])
        .sheet(isPresented: $showBookingFlow) {
            ArenaBookingRequestView(
                venue: venue,
                model: captureFlow,
                openRoute: openRoute
            )
        }
        .accessibilityIdentifier("kwils.arena.venue.detail")
    }

    private var gallery: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                if venue.resolvedImages.isEmpty {
                    ReferenceAssetImage(name: venue.imageName, height: 176, radius: 14)
                        .frame(width: 270)
                } else {
                    ForEach(venue.resolvedImages.sorted { $0.sortOrder < $1.sortOrder }) { image in
                        ReferenceAssetImage(name: image.mediaPath, height: 176, radius: 14)
                            .frame(width: 270)
                    }
                }
            }
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(venue.name)
                .font(.system(size: 24, weight: .black))
                .foregroundStyle(ReferenceDesign.ink)
            HStack(spacing: 8) {
                detailPill("★ \(venue.ratingText) · \(venue.reviewCount) 评")
                detailPill(venue.distanceText)
                detailPill(venue.priceText + " 起")
            }
            Text(venue.address)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ReferenceDesign.secondary)
            Text(venue.openingHours)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(venue.isOpenNow ? ReferenceDesign.limeDark : ReferenceDesign.secondary)
            Text(venue.facilitiesText)
                .font(.system(size: 11))
                .foregroundStyle(ReferenceDesign.secondary)
        }
    }

    private var courtList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Court list")
                .font(.system(size: 15, weight: .black))
                .foregroundStyle(ReferenceDesign.ink)
            ForEach(venue.resolvedCourts) { court in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(court.name)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(ReferenceDesign.ink)
                        Text("\(court.sportType.rawValue) · \(court.surface.rawValue)")
                            .font(.system(size: 10))
                            .foregroundStyle(ReferenceDesign.secondary)
                    }
                    Spacer()
                    detailPill(court.status.rawValue)
                }
                .padding(10)
                .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private var captureBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Kwils Capture")
                .font(.system(size: 15, weight: .black))
                .foregroundStyle(ReferenceDesign.ink)
            if let capability = venue.captureCapability, capability.supported {
                Text(capability.summary)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ReferenceDesign.ink)
                Text(capability.detail)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ReferenceDesign.secondary)
                detailPill("开始录像请前往 Record")
            } else {
                Text("该场馆尚未部署 Kwils 录像系统。")
                    .font(.system(size: 12))
                    .foregroundStyle(ReferenceDesign.secondary)
            }
        }
        .padding(12)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var locationBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Location")
                .font(.system(size: 15, weight: .black))
                .foregroundStyle(ReferenceDesign.ink)
            Text("\(venue.displayCity) \(venue.displayDistrict)")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(ReferenceDesign.secondary)
            Text("\(venue.latitude), \(venue.longitude)")
                .font(.system(size: 11))
                .foregroundStyle(ReferenceDesign.tertiary)
        }
    }

    private var ctaBlock: some View {
        Button {
            showBookingFlow = true
        } label: {
            Text("预订请求")
                .font(.system(size: 14, weight: .black))
                .foregroundStyle(ReferenceDesign.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("kwils.arena.booking.request")
    }

    private func detailPill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(ReferenceDesign.ink)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(ReferenceDesign.canvas, in: Capsule())
    }
}

private struct ArenaBookingRequestView: View {
    let venue: ArenaVenue
    let model: ArenaCaptureFlowModel
    let openRoute: (AppRoute) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selectedCourtID: UUID?
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            Form {
                Section("场馆") {
                    Text(venue.name)
                    Text(venue.openingHours)
                }
                if model.currentBooking?.venueId == venue.id {
                    bookingDetail
                } else {
                    Section("场地") {
                        Picker("Court", selection: $selectedCourtID) {
                            ForEach(venue.resolvedCourts) { court in
                                Text(court.name).tag(Optional(court.id))
                            }
                        }
                    }
                    Section("状态") {
                        Text("Phase 4 Venue Capture Network Simulator · 非真实下单，不包含支付。")
                        Text(model.availabilityMessage)
                            .accessibilityIdentifier("kwils.arena.capture.availability")
                    }
                    Section {
                        Button("创建测试预约") {
                            guard let selectedCourtID else { return }
                            isWorking = true
                            Task {
                                await model.createPreviewBooking(venue: venue, courtID: selectedCourtID)
                                isWorking = false
                            }
                        }
                        .disabled(selectedCourtID == nil || isWorking || !store.isAuthenticated)
                        .accessibilityIdentifier("kwils.arena.booking.create.preview")
                    } footer: {
                        if !store.isAuthenticated {
                            Text("登录后才能建立场馆录像预约。")
                                .accessibilityIdentifier("kwils.arena.booking.login.required")
                        }
                    }
                }
            }
            .navigationTitle("Booking Request")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .onAppear {
            selectedCourtID = venue.resolvedCourts.first?.id
            if let courtID = selectedCourtID {
                Task { await model.refreshAvailability(venue: venue, courtID: courtID) }
            }
        }
        .onChange(of: selectedCourtID) { _, courtID in
            guard let courtID else { return }
            Task { await model.refreshAvailability(venue: venue, courtID: courtID) }
        }
    }

    @ViewBuilder
    private var bookingDetail: some View {
        Section("Booking Detail") {
            LabeledContent("状态", value: model.bookingPageState.title)
            LabeledContent("场地", value: model.currentCourtName(in: venue))
            if let reservation = model.currentReservation {
                LabeledContent("Capture", value: reservation.status.rawValue)
            }
            Text(model.bookingStatusMessage)
        }

        if model.bookingPageState == .upcoming || model.bookingPageState == .normal {
            Section {
                Button("Check In") {
                    isWorking = true
                    Task {
                        await model.checkIn()
                        isWorking = false
                    }
                }
                .disabled(isWorking)
                .accessibilityIdentifier("kwils.arena.booking.checkin")
            }
        }

        if model.bookingPageState == .readyForCapture {
            Section {
                Button("开始记录") {
                    isWorking = true
                    Task {
                        if let route = await model.prepareVenueCaptureRoute() {
                            openRoute(route)
                        }
                        isWorking = false
                    }
                }
                .disabled(isWorking)
                .accessibilityIdentifier("kwils.arena.booking.start.capture")
            }
        }

        if model.bookingPageState == .captureUnavailable {
            Section("场馆设备不可用") {
                Button("重新检测") {
                    Task { await model.reconnectVenueCamera() }
                }
                .accessibilityIdentifier("kwils.arena.booking.reconnect")
                Button("使用 iPhone 录像") {
                    if let route = model.preparePhoneFallbackRoute() {
                        openRoute(route)
                    }
                }
                .accessibilityIdentifier("kwils.arena.booking.phone.fallback")
                Button("放弃录像", role: .cancel) {
                    model.abandonCapture()
                }
                .accessibilityIdentifier("kwils.arena.booking.capture.abandon")
            }
        }

        if [.normal, .upcoming, .readyForCapture, .captureUnavailable].contains(model.bookingPageState) {
            Section {
                Button("取消 Booking", role: .destructive) {
                    Task { await model.cancelBooking() }
                }
                .accessibilityIdentifier("kwils.arena.booking.cancel")
            }
        }

        if model.bookingPageState == .capturing {
            Section {
                Text("RecordingSession 正在 Record 中进行，Arena 不控制摄像机。")
            }
        }

        if model.bookingPageState == .completed, let reference = model.currentSessionReference {
            Section {
                Text("录像已完成")
                Button("查看录像") {
                    openRoute(.sessionDetail(id: reference.recordingId))
                }
                .accessibilityIdentifier("kwils.arena.booking.view.session")
            }
        }
    }
}

@MainActor
@Observable
final class ArenaViewModel {
    var searchState = ArenaSearchState(center: ArenaFixtures.supportedCities.first?.coordinate ?? .fallback)
    var selectedCity: ArenaCity
    let availableCities: [ArenaCity]
    var venues: [ArenaVenue] = []
    var matches: [ArenaMatch] = []
    var events: [ArenaEvent] = []
    var sourceLabel = "预览服务"
    var locationMode: ArenaLocationMode = .manual
    var userCoordinate: ArenaCoordinate?
    private(set) var joiningMatchIDs: Set<UUID> = []

    private var didLoad = false
    private var searchTask: Task<Void, Never>?
    private let repository: any ArenaRepository
    private let locationService: any LocationServicing
    private(set) var currentUser: ArenaUser?
    let showsComingSoonState: Bool
    private let demoDataEnabled: Bool

    init(
        repository: (any ArenaRepository)? = nil,
        locationService: (any LocationServicing)? = nil,
        currentUser: ArenaUser? = nil,
        demoDataEnabled: Bool = ArenaDemoPolicy.isDemoDataEnabled
    ) {
        self.demoDataEnabled = demoDataEnabled
        self.showsComingSoonState = repository == nil && !demoDataEnabled
        if let repository {
            self.repository = repository
        } else {
            self.repository = demoDataEnabled ? ArenaPreviewRepository() : ArenaUnavailableRepository()
        }
        self.locationService = locationService ?? LocationService()
        self.currentUser = currentUser
        self.availableCities = ArenaFixtures.supportedCities
        self.selectedCity = ArenaFixtures.supportedCities.first ?? .fallback
        if self.showsComingSoonState {
            self.sourceLabel = "即将开放"
        }
    }

    var locationHeadline: String {
        switch locationMode {
        case .manual:
            switch locationService.authorizationState {
            case .notDetermined:
                return "\(selectedCity.name) · 未请求定位"
            case .denied:
                return "\(selectedCity.name) · 定位被拒绝"
            case .restricted:
                return "\(selectedCity.name) · 定位受限"
            case .unavailable:
                return "\(selectedCity.name) · 定位不可用"
            case .authorized:
                return "\(selectedCity.name) · 手动城市"
            }
        case .current:
            return "\(selectedCity.name) · 已按当前位置选择"
        }
    }

    var filteredVenues: [ArenaVenue] {
        venues
    }

    var filteredMatches: [ArenaMatch] {
        matches.sorted { $0.startAt < $1.startAt }
    }

    var filteredEvents: [ArenaEvent] {
        events.filter { event in
            searchState.query.isEmpty || event.searchIndex.localizedCaseInsensitiveContains(searchState.query)
        }
        .sorted { $0.startDate < $1.startDate }
    }

    var mapRegion: MKCoordinateRegion {
        searchState.region
    }

    var localSportsCount: Int {
        filteredVenues.count + filteredMatches.count + filteredEvents.count
    }

    var availableMatchCount: Int {
        filteredMatches.filter { $0.status.allowsJoin }.count
    }

    var kwilsSupportedVenueCount: Int {
        filteredVenues.filter(\.kwilsSupported).count
    }

    var localSportsSummary: String {
        "\(selectedCity.shortName) 当前区域内有 \(filteredVenues.count) 个场馆、\(availableMatchCount) 个可加入球局、\(filteredEvents.count) 个赛事活动。"
    }

    /// 登录态变化时调用；已加载过则重新拉取，让 `userJoined` 等按新用户刷新。
    func updateCurrentUser(_ user: ArenaUser?) async {
        guard user != currentUser else { return }
        currentUser = user
        if didLoad {
            await reload()
        }
    }

    func loadIfNeeded() async {
        guard !didLoad else { return }
        didLoad = true
        await reload()
    }

    func selectCity(_ city: ArenaCity) async {
        selectedCity = city
        locationMode = .manual
        userCoordinate = nil
        searchState.center = city.coordinate
        searchState.pendingRegion = nil
        await reload()
    }

    func useCurrentLocation() async -> String? {
        switch await locationService.requestCurrentLocation() {
        case .success(let coordinate):
            userCoordinate = coordinate
            let city = ArenaFixtures.nearestCity(to: coordinate.clCoordinate, within: availableCities)
            selectedCity = city
            locationMode = .current
            searchState.center = coordinate
            searchState.pendingRegion = nil
            await reload()
            return "已切换到当前位置附近的 \(city.name)。"
        case .failure(.denied):
            locationMode = .manual
            return "定位被拒绝，Arena 继续支持手动选择城市和搜索区域。"
        case .failure(.restricted):
            locationMode = .manual
            return "当前设备限制了定位，已保留手动城市入口。"
        case .failure(.unavailable):
            locationMode = .manual
            return "系统定位服务未开启，已保留手动城市入口。"
        case .failure(.notDetermined):
            locationMode = .manual
            return "定位尚未授权，请使用当前位置按钮重新确认或手动选择城市。"
        case .failure(.authorized):
            locationMode = .manual
            return "定位状态需要重新确认，请再次点击当前位置或手动选择城市。"
        }
    }

    func selectVenue(_ venue: ArenaVenue) {
        searchState.selectedVenueID = venue.id
    }

    func scheduleSearch() {
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            await self?.searchCurrentArea()
        }
    }

    func searchCurrentArea() async {
        await reload()
    }

    func searchPendingMapRegion() async {
        guard let region = searchState.pendingRegion else { return }
        searchState.apply(region: region)
        await reload()
    }

    func join(matchID: UUID) async -> String? {
        guard let match = matches.first(where: { $0.id == matchID }) else { return nil }
        guard canJoin(match) else { return "当前状态不能加入该球局。" }
        guard !joiningMatchIDs.contains(matchID) else { return nil }

        joiningMatchIDs.insert(matchID)
        defer { joiningMatchIDs.remove(matchID) }

        do {
            let confirmed = try await repository.joinMatch(
                matchID: matchID,
                user: currentUser
            )
            replaceMatch(confirmed)
            return "服务已确认加入「\(confirmed.name)」。"
        } catch ArenaJoinError.matchFull {
            await reload()
            return "最后一个位置刚被别人确认，当前球局已满。"
        } catch ArenaJoinError.alreadyJoined {
            await reload()
            return "你已经加入该球局。"
        } catch ArenaJoinError.matchClosed {
            await reload()
            return "该球局状态已变化，暂时不能加入。"
        } catch ArenaJoinError.authenticationRequired {
            return "请先登录后再加入球局。"
        } catch ArenaJoinError.serviceUnavailable {
            return "约球服务即将开放，暂不支持加入球局。"
        } catch {
            return "加入球局失败，请稍后重试。"
        }
    }

    func canJoin(_ match: ArenaMatch) -> Bool {
        match.status.allowsJoin && !match.userJoined
    }

    func isJoining(_ matchID: UUID) -> Bool {
        joiningMatchIDs.contains(matchID)
    }

    func joinButtonTitle(for match: ArenaMatch) -> String {
        if isJoining(match.id) {
            return "loading"
        }
        if match.userJoined {
            return "joined"
        }
        if !match.status.allowsJoin {
            return match.status.rawValue
        }
        return "加入球局"
    }

    func joinButtonBackground(for match: ArenaMatch) -> Color {
        if isJoining(match.id) || match.userJoined {
            return ReferenceDesign.canvas
        }
        return canJoin(match) ? ReferenceDesign.lime : ReferenceDesign.canvas
    }

    func joinButtonForeground(for match: ArenaMatch) -> Color {
        if canJoin(match) && !isJoining(match.id) {
            return ReferenceDesign.ink
        }
        return ReferenceDesign.secondary
    }

    func venue(for venueID: UUID) -> ArenaVenue? {
        venuesByID[venueID]
    }

    private var venuesByID: [UUID: ArenaVenue] {
        Dictionary(uniqueKeysWithValues: venues.map { ($0.id, $0) })
    }

    private func reload() async {
        let venueQuery = ArenaVenueQuery(
            latitude: searchState.center.latitude,
            longitude: searchState.center.longitude,
            radiusMeters: searchState.radiusMeters,
            filters: searchState.venueFilters,
            text: searchState.query,
            city: selectedCity.name
        )
        let matchQuery = ArenaMatchQuery(
            latitude: searchState.center.latitude,
            longitude: searchState.center.longitude,
            radiusMeters: searchState.radiusMeters,
            filters: searchState.matchFilters,
            text: searchState.query,
            city: selectedCity.name
        )
        async let content = repository.content(for: selectedCity.id)
        async let queriedVenues = repository.nearbyVenues(venueQuery)
        async let queriedMatches = repository.matches(matchQuery)
        let loadedContent = await content
        venues = await queriedVenues
        matches = await queriedMatches
        events = loadedContent.events
        sourceLabel = loadedContent.sourceLabel
    }

    private func replaceMatch(_ match: ArenaMatch) {
        guard let index = matches.firstIndex(where: { $0.id == match.id }) else { return }
        matches[index] = match
    }
}

protocol LocationServicing: AnyObject {
    @MainActor var authorizationState: LocationAuthorizationState { get }
    @MainActor func requestCurrentLocation() async -> Result<ArenaCoordinate, LocationAuthorizationState>
}

enum LocationAuthorizationState: Error, Equatable {
    case notDetermined
    case authorized
    case denied
    case restricted
    case unavailable
}

@MainActor
final class LocationService: NSObject, LocationServicing, @preconcurrency CLLocationManagerDelegate {
    private var manager: CLLocationManager?
    private var continuation: CheckedContinuation<Result<ArenaCoordinate, LocationAuthorizationState>, Never>?

    var authorizationState: LocationAuthorizationState {
        guard CLLocationManager.locationServicesEnabled() else { return .unavailable }
        return Self.authorizationState(from: manager?.authorizationStatus ?? CLLocationManager().authorizationStatus)
    }

    func requestCurrentLocation() async -> Result<ArenaCoordinate, LocationAuthorizationState> {
        guard CLLocationManager.locationServicesEnabled() else {
            return .failure(.unavailable)
        }

        if manager == nil {
            let manager = CLLocationManager()
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyKilometer
            self.manager = manager
        }

        guard let manager else {
            return .failure(.unavailable)
        }

        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            return await requestLocation(manager)
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                self.continuation = continuation
                manager.requestWhenInUseAuthorization()
            }
        case .denied:
            return .failure(.denied)
        case .restricted:
            return .failure(.restricted)
        @unknown default:
            return .failure(.unavailable)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard let continuation else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            self.continuation = nil
            Task { continuation.resume(returning: await requestLocation(manager)) }
        case .denied:
            self.continuation = nil
            continuation.resume(returning: .failure(.denied))
        case .restricted:
            self.continuation = nil
            continuation.resume(returning: .failure(.restricted))
        case .notDetermined:
            break
        @unknown default:
            self.continuation = nil
            continuation.resume(returning: .failure(.unavailable))
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let continuation else { return }
        self.continuation = nil
        guard let location = locations.last else {
            continuation.resume(returning: .failure(.unavailable))
            return
        }
        continuation.resume(returning: .success(ArenaCoordinate(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(returning: .failure(.unavailable))
    }

    private func requestLocation(_ manager: CLLocationManager) async -> Result<ArenaCoordinate, LocationAuthorizationState> {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            manager.requestLocation()
        }
    }

    static func authorizationState(from status: CLAuthorizationStatus) -> LocationAuthorizationState {
        switch status {
        case .notDetermined:
            return .notDetermined
        case .authorizedAlways, .authorizedWhenInUse:
            return .authorized
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .unavailable
        }
    }
}

protocol ArenaRepository: Sendable {
    func content(for cityID: String) async -> ArenaCityContent
    func nearbyVenues(_ query: ArenaVenueQuery) async -> [ArenaVenue]
    func matches(_ query: ArenaMatchQuery) async -> [ArenaMatch]
    func joinMatch(matchID: UUID, user: ArenaUser?) async throws -> ArenaMatch
    func leaveMatch(matchID: UUID, user: ArenaUser?) async throws -> ArenaMatch
    func matchUpdates(matchID: UUID) -> AsyncStream<ArenaMatch>
}

enum ArenaJoinError: Error, Equatable {
    case matchFull
    case alreadyJoined
    case matchClosed
    case authenticationRequired
    case hostExitRequiresTransfer
    case notFound
    case serviceUnavailable
}

/// Arena 数据源与演示开关策略。
/// 真实后端接通前，正式版（非 DEBUG）始终关闭模拟数据与模拟签到流程，仅展示诚实空状态。
enum ArenaDemoPolicy {
    static let demoEnvironmentKey = "KWILS_ARENA_DEMO"
    static let previewEnvironmentKey = "KWILS_PREVIEW"
    /// 真实 Arena 后端尚未接入；接通并完成 Staging 验收后再由独立 PR 切换。
    static let hasRealBackend = false

    static func isDemoDataEnabled(
        isDebugBuild: Bool,
        environment: [String: String]
    ) -> Bool {
        guard isDebugBuild else { return false }
        return environment[demoEnvironmentKey] == "1"
            || environment[previewEnvironmentKey] == "1"
    }

    static var isDemoDataEnabled: Bool {
        #if DEBUG
        isDemoDataEnabled(isDebugBuild: true, environment: ProcessInfo.processInfo.environment)
        #else
        false
        #endif
    }

    static func isCaptureFlowAllowed(
        venueCaptureFlagEnabled: Bool,
        hasRealBackend: Bool,
        isDemoDataEnabled: Bool
    ) -> Bool {
        if hasRealBackend {
            return venueCaptureFlagEnabled
        }
        return isDemoDataEnabled && venueCaptureFlagEnabled
    }
}

/// 真实后端接入前的正式版占位仓储：不返回任何模拟场馆、价格、空场、球局或赛事，
/// 也不伪造加入/退出成功。
actor ArenaUnavailableRepository: ArenaRepository {
    func content(for cityID: String) async -> ArenaCityContent {
        .comingSoon
    }

    func nearbyVenues(_ query: ArenaVenueQuery) async -> [ArenaVenue] {
        []
    }

    func matches(_ query: ArenaMatchQuery) async -> [ArenaMatch] {
        []
    }

    func joinMatch(matchID: UUID, user: ArenaUser?) async throws -> ArenaMatch {
        throw ArenaJoinError.serviceUnavailable
    }

    func leaveMatch(matchID: UUID, user: ArenaUser?) async throws -> ArenaMatch {
        throw ArenaJoinError.serviceUnavailable
    }

    nonisolated func matchUpdates(matchID: UUID) -> AsyncStream<ArenaMatch> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }
}

actor ArenaPreviewRepository: ArenaRepository {
    private var storage: [String: ArenaCityContent]
    private let joinDelayNanoseconds: UInt64

    init(
        storage: [String: ArenaCityContent] = ArenaFixtures.cityContent,
        joinDelayNanoseconds: UInt64? = nil
    ) {
        self.storage = storage
        self.joinDelayNanoseconds = joinDelayNanoseconds ?? ArenaPreviewRepository.defaultJoinDelayNanoseconds
    }

    func content(for cityID: String) async -> ArenaCityContent {
        storage[cityID] ?? ArenaCityContent.empty
    }

    func nearbyVenues(_ query: ArenaVenueQuery) async -> [ArenaVenue] {
        storage.values
            .flatMap(\.venues)
            .filter { venue in
                query.matches(venue)
            }
            .sorted { lhs, rhs in
                query.distanceMeters(to: lhs.coordinate) < query.distanceMeters(to: rhs.coordinate)
            }
    }

    func matches(_ query: ArenaMatchQuery) async -> [ArenaMatch] {
        let venues = storage.values.flatMap(\.venues)
        let venuesByID = Dictionary(uniqueKeysWithValues: venues.map { ($0.id, $0) })
        return storage.values
            .flatMap(\.matches)
            .filter { match in
                guard let venue = venuesByID[match.venueID] else { return false }
                return query.matches(match, venue: venue)
            }
            .sorted { $0.startAt < $1.startAt }
    }

    func joinMatch(matchID: UUID, user: ArenaUser?) async throws -> ArenaMatch {
        guard let user else { throw ArenaJoinError.authenticationRequired }

        try await Task.sleep(nanoseconds: joinDelayNanoseconds)

        guard let cityID = cityID(containing: matchID),
              var content = storage[cityID]
        else {
            throw ArenaJoinError.notFound
        }
        guard let index = content.matches.firstIndex(where: { $0.id == matchID }) else {
            throw ArenaJoinError.notFound
        }

        var match = content.matches[index]
        if match.participants.isEmpty {
            match.participants = ArenaMatchParticipant.seed(for: match)
        }
        if !match.status.allowsJoin {
            if match.status == .full || match.joinedCount >= match.capacity {
                match.status = .full
                content.matches[index] = match
                storage[cityID] = content
                throw ArenaJoinError.matchFull
            }
            throw ArenaJoinError.matchClosed
        }
        if match.participants.contains(where: { $0.userID == user.id && $0.status == .joined }) {
            throw ArenaJoinError.alreadyJoined
        }
        guard match.joinedCount < match.capacity else {
            match.status = .full
            content.matches[index] = match
            storage[cityID] = content
            throw ArenaJoinError.matchFull
        }

        match.participants.append(ArenaMatchParticipant(
            matchID: match.id,
            userID: user.id,
            displayName: user.displayName,
            role: .player,
            status: .joined,
            joinedAt: Date()
        ))
        match.joinedCount = match.participants.filter { $0.status == .joined }.count
        // 返回值是调用者视角：刚加入的人就是调用者。
        match.userJoined = true
        if !match.memberNames.contains(user.displayName) {
            match.memberNames.append(user.displayName)
        }
        match.status = match.joinedCount >= match.capacity ? .full : (match.missingCount == 1 ? .almostFull : .open)

        content.matches[index] = match
        storage[cityID] = content
        return match
    }

    func leaveMatch(matchID: UUID, user: ArenaUser?) async throws -> ArenaMatch {
        guard let user else { throw ArenaJoinError.authenticationRequired }
        guard let cityID = cityID(containing: matchID),
              var content = storage[cityID],
              let index = content.matches.firstIndex(where: { $0.id == matchID })
        else {
            throw ArenaJoinError.notFound
        }

        var match = content.matches[index]
        if match.participants.isEmpty {
            match.participants = ArenaMatchParticipant.seed(for: match)
        }
        guard match.status.allowsJoin else { throw ArenaJoinError.matchClosed }
        guard let participantIndex = match.participants.firstIndex(where: { $0.userID == user.id && $0.status == .joined }) else {
            throw ArenaJoinError.notFound
        }

        if match.hostUserID == user.id {
            let rule = ArenaMatchDomainService.hostLeaveRule(for: match)
            switch rule {
            case .transferRequired:
                throw ArenaJoinError.hostExitRequiresTransfer
            case .cancelMatch:
                match.status = .cancelled
            case .allowed:
                break
            }
        }

        match.participants[participantIndex].status = .left
        match.joinedCount = match.participants.filter { $0.status == .joined }.count
        match.userJoined = false
        if match.status != .cancelled {
            match.status = match.joinedCount >= match.capacity ? .full : (match.missingCount == 1 ? .almostFull : .open)
        }
        content.matches[index] = match
        storage[cityID] = content
        return match
    }

    nonisolated func matchUpdates(matchID: UUID) -> AsyncStream<ArenaMatch> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }

    private static var defaultJoinDelayNanoseconds: UInt64 {
        let environment = ProcessInfo.processInfo.environment
        if let rawValue = environment["KWILS_ARENA_JOIN_DELAY_MS"],
           let milliseconds = UInt64(rawValue)
        {
            return milliseconds * 1_000_000
        }
        return 600_000_000
    }

    private func cityID(containing matchID: UUID) -> String? {
        storage.first { _, content in
            content.matches.contains { $0.id == matchID }
        }?.key
    }
}

enum ArenaLocationMode {
    case manual
    case current
}

struct ArenaCity: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let shortName: String
    let coordinate: ArenaCoordinate

    static let fallback = ArenaCity(
        id: "shanghai-pudong",
        name: "上海市 浦东新区",
        shortName: "浦东",
        coordinate: ArenaCoordinate(latitude: 31.2304, longitude: 121.5447)
    )
}

struct ArenaCoordinate: Hashable, Sendable {
    let latitude: Double
    let longitude: Double

    static let fallback = ArenaCoordinate(latitude: 31.2304, longitude: 121.5447)

    var clCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct ArenaSearchState {
    var query = ""
    var center: ArenaCoordinate
    var radiusMeters = 5_000
    var venueFilters = VenueFilter()
    var matchFilters = MatchFilter()
    var selectedVenueID: UUID?
    var pendingRegion: MKCoordinateRegion?

    var region: MKCoordinateRegion {
        MKCoordinateRegion(
            center: center.clCoordinate,
            latitudinalMeters: CLLocationDistance(radiusMeters * 2),
            longitudinalMeters: CLLocationDistance(radiusMeters * 2)
        )
    }

    var hasPendingMapSearch: Bool {
        pendingRegion != nil
    }

    mutating func apply(region: MKCoordinateRegion) {
        center = ArenaCoordinate(latitude: region.center.latitude, longitude: region.center.longitude)
        radiusMeters = max(1_000, Int(max(region.span.latitudeDelta, region.span.longitudeDelta) * 111_000 / 2))
        pendingRegion = nil
    }
}

struct VenueFilter: Equatable, Sendable {
    var distanceKilometers = 5
    var maxPriceFrom = 120
    var minimumRating = 4.5
    var openNow = false
    var kwilsSupported = false
    var facilities: Set<ArenaVenueFacility> = []
}

struct MatchFilter: Equatable, Sendable {
    var date: Date?
    var distanceKilometers = 5
    var skillBand: ArenaSkillBand = .all
    var availableOnly = true
    var maxPrice = 120
    var level: Int?
}

struct ArenaVenueQuery: Equatable, Sendable {
    let latitude: Double
    let longitude: Double
    let radiusMeters: Int
    let filters: VenueFilter
    let text: String
    let city: String?

    func matches(_ venue: ArenaVenue) -> Bool {
        let distance = distanceMeters(to: venue.coordinate)
        let queryText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchesText = queryText.isEmpty || venue.searchIndex.localizedCaseInsensitiveContains(queryText)
        let matchesRadius = distance <= min(radiusMeters, filters.distanceKilometers * 1_000)
        let matchesPrice = venue.priceFrom <= filters.maxPriceFrom
        let matchesRating = venue.rating >= filters.minimumRating
        let matchesBusiness = !filters.openNow || venue.isOpenNow
        let matchesKwils = !filters.kwilsSupported || venue.kwilsSupported
        let matchesFacilities = filters.facilities.isSubset(of: Set(venue.facilities))
        return matchesText && matchesRadius && matchesPrice && matchesRating && matchesBusiness && matchesKwils && matchesFacilities
    }

    func distanceMeters(to coordinate: ArenaCoordinate) -> Int {
        let source = CLLocation(latitude: latitude, longitude: longitude)
        let target = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return Int(source.distance(from: target))
    }
}

struct ArenaMatchQuery: Equatable, Sendable {
    let latitude: Double
    let longitude: Double
    let radiusMeters: Int
    let filters: MatchFilter
    let text: String
    let city: String?

    func matches(_ match: ArenaMatch, venue: ArenaVenue) -> Bool {
        let venueQuery = ArenaVenueQuery(
            latitude: latitude,
            longitude: longitude,
            radiusMeters: min(radiusMeters, filters.distanceKilometers * 1_000),
            filters: VenueFilter(distanceKilometers: filters.distanceKilometers),
            text: "",
            city: city
        )
        let queryText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchesText = queryText.isEmpty || match.searchIndex.localizedCaseInsensitiveContains(queryText) || venue.searchIndex.localizedCaseInsensitiveContains(queryText)
        let matchesDistance = venueQuery.distanceMeters(to: venue.coordinate) <= min(radiusMeters, filters.distanceKilometers * 1_000)
        let matchesSkill = filters.skillBand == .all || match.skillRange.contains(filters.skillBand)
        let matchesLevel = filters.level.map { level in
            ArenaLevelRecommendationEngine.levelRange.contains(level)
                && match.skillMin <= Double(level) && Double(level) <= match.skillMax
        } ?? true
        let matchesAvailability = !filters.availableOnly || match.status.allowsJoin
        let matchesPrice = match.price <= filters.maxPrice
        return matchesText && matchesDistance && matchesSkill && matchesLevel && matchesAvailability && matchesPrice
    }
}

struct ArenaUser: Equatable, Sendable {
    let id: UUID
    let displayName: String

    static let currentPreview = ArenaUser(
        id: UUID(uuidString: "24000000-0000-0000-0000-000000000001")!,
        displayName: "你"
    )
}

extension ArenaUser {
    /// Arena 只认真实登录态：游客、未知、加载中、错误一律视为未登录（nil）。
    init?(authState: AuthState) {
        guard case .authenticated(let user) = authState else { return nil }
        self.init(id: user.id, displayName: user.profile.nickname)
    }
}

enum ArenaVenueFacility: String, CaseIterable, Hashable, Sendable {
    case airConditioning = "空调"
    case shower = "淋浴"
    case parking = "停车"
    case lockerRoom = "更衣室"
    case racketRental = "球拍租赁"
    case cafe = "简餐"
}

enum ArenaSkillBand: String, CaseIterable, Hashable, Sendable {
    case all = "全部"
    case beginner = "新手"
    case intermediate = "中级"
    case advanced = "高级"
}

enum ArenaBookingState: Sendable {
    case connected
    case waitingIntegration
}

enum ArenaSportType: String, CaseIterable, Hashable, Sendable {
    case badminton
    case tennis
    case pickleball
}

enum ArenaCourtSurface: String, CaseIterable, Hashable, Sendable {
    case wood
    case pvc
    case synthetic
}

enum ArenaCourtStatus: String, CaseIterable, Hashable, Sendable {
    case available
    case occupied
    case maintenance
}

struct ArenaCourt: Identifiable, Hashable, Sendable {
    let id: UUID
    let venueID: UUID
    let name: String
    let sportType: ArenaSportType
    let surface: ArenaCourtSurface
    let status: ArenaCourtStatus
}

struct ArenaVenueImage: Identifiable, Hashable, Sendable {
    let id: UUID
    let venueID: UUID
    let mediaPath: String
    let sortOrder: Int
}

enum VenueCaptureMode: String, Codable, CaseIterable, Hashable, Sendable {
    case official
    case personal
    case venueManaged = "venue_managed"
}

enum VenueCaptureCapabilityStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case available
    case limited
    case maintenance
    case unavailable
}

struct VenueCaptureCapability: Identifiable, Codable, Hashable, Sendable {
    var id: UUID { venueId }
    let venueId: UUID
    let supported: Bool
    let supportedCourtIds: [UUID]
    let captureMode: VenueCaptureMode
    let cameraCount: Int?
    let availability: VenueCaptureCapabilityStatus
    let requiresBooking: Bool
    let supportsMultiCamera: Bool
    let supportsLivePreview: Bool

    var summary: String {
        let cameras = cameraCount.map { "\($0) cameras" } ?? "camera count pending"
        return "\(captureMode.rawValue) · \(cameras) · \(availability.rawValue)"
    }

    var detail: String {
        let courtCount = supportedCourtIds.count
        let booking = requiresBooking ? "需有效预约" : "无需预约"
        let multi = supportsMultiCamera ? "多机位" : "单机位"
        let preview = supportsLivePreview ? "支持预览" : "不支持预览"
        return "\(courtCount) 个场地 · \(booking) · \(multi) · \(preview)"
    }
}

struct ArenaCaptureTimeRange: Codable, Hashable, Sendable {
    let startAt: Date
    let endAt: Date

    var isValid: Bool { startAt < endAt }

    func overlaps(_ other: ArenaCaptureTimeRange) -> Bool {
        startAt < other.endAt && endAt > other.startAt
    }
}

enum VenueCaptureAvailabilityStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case available
    case reserved
    case occupied
    case offline
    case maintenance
    case unsupported
}

struct VenueCaptureAvailability: Codable, Hashable, Sendable {
    let venueId: UUID
    let courtId: UUID
    let timeRange: ArenaCaptureTimeRange
    let status: VenueCaptureAvailabilityStatus
    let checkedAt: Date

    var isBookable: Bool { status == .available }

    var consumerLabel: String {
        switch status {
        case .available: "Kwils Capture Available"
        case .offline, .maintenance: "当前录像设备暂不可用"
        case .reserved, .occupied: "该时段 Kwils Capture 不可用"
        case .unsupported: "该场地不支持 Kwils Capture"
        }
    }
}

enum VenueEdgeHealthState: String, Codable, CaseIterable, Hashable, Sendable {
    case available
    case offline
    case maintenance
}

struct VenueEdgeHealthSummary: Codable, Hashable, Sendable {
    let venueId: UUID
    let courtId: UUID
    let state: VenueEdgeHealthState
    let checkedAt: Date
}

enum CaptureReadinessStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case bookable
    case ready
    case unavailable
}

struct CaptureReadiness: Codable, Hashable, Sendable {
    let availability: VenueCaptureAvailability
    let status: CaptureReadinessStatus

    var consumerLabel: String {
        status == .unavailable ? "不可用" : "可用"
    }

    static func evaluate(
        availability: VenueCaptureAvailability,
        reservation: CaptureReservation?
    ) -> CaptureReadiness {
        let status: CaptureReadinessStatus
        if availability.status != .available {
            status = .unavailable
        } else if reservation?.status == .checkedIn {
            status = .ready
        } else {
            status = .bookable
        }
        return CaptureReadiness(availability: availability, status: status)
    }
}

enum VenueOperatorPermission: String, Codable, CaseIterable, Hashable, Sendable {
    case viewAssignments = "view_assignments"
    case manageMaintenance = "manage_maintenance"
}

struct VenueOperatorRole: Codable, Hashable, Sendable {
    let userId: UUID
    let venueId: UUID
    let permissions: Set<VenueOperatorPermission>
}

struct VenueDeviceAssignment: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let venueId: UUID
    let courtId: UUID
    let deviceId: String
    let isActive: Bool
}

struct ArenaVenue: Identifiable, Hashable, Sendable {
    let id: UUID
    let cityID: String
    let imageName: String
    let name: String
    let addressLine: String
    let coordinate: ArenaCoordinate
    var city: String = ""
    var district: String = ""
    let distanceMeters: Int
    let rating: Double
    var reviewCount: Int = 0
    let pricePerHour: Int
    let hoursText: String
    let isOpenNow: Bool
    let facilities: [ArenaVenueFacility]
    let skillBands: [ArenaSkillBand]
    let bookingState: ArenaBookingState
    var createdAt: Date = Date()
    var courts: [ArenaCourt] = []
    var images: [ArenaVenueImage] = []
    var captureCapability: VenueCaptureCapability? = nil

    var address: String {
        addressLine
    }

    var latitude: Double {
        coordinate.latitude
    }

    var longitude: Double {
        coordinate.longitude
    }

    var priceFrom: Int {
        pricePerHour
    }

    var openingHours: String {
        hoursText
    }

    var kwilsSupported: Bool {
        captureCapability?.supported == true
    }

    var displayCity: String {
        city.isEmpty ? String(cityID.split(separator: "-").first ?? "") : city
    }

    var displayDistrict: String {
        district.isEmpty ? String(cityID.split(separator: "-").dropFirst().joined(separator: " ")) : district
    }

    var resolvedCourts: [ArenaCourt] {
        if !courts.isEmpty { return courts }
        return [
            ArenaCourt(
                id: Self.previewCourtID(venueID: id, index: 0),
                venueID: id,
                name: "1 号场",
                sportType: .badminton,
                surface: .wood,
                status: .available
            ),
            ArenaCourt(
                id: Self.previewCourtID(venueID: id, index: 1),
                venueID: id,
                name: "2 号场",
                sportType: .badminton,
                surface: .pvc,
                status: isOpenNow ? .occupied : .maintenance
            )
        ]
    }

    static func previewCourtID(venueID: UUID, index: Int) -> UUID {
        UUID(uuidString: String(
            format: "28000000-0000-0000-%04d-%@",
            index,
            String(venueID.uuidString.suffix(12))
        )) ?? venueID
    }

    var resolvedImages: [ArenaVenueImage] {
        if !images.isEmpty { return images }
        return [
            ArenaVenueImage(
                id: UUID(uuidString: "29000000-0000-0000-0000-\(String(id.uuidString.suffix(12)))") ?? UUID(),
                venueID: id,
                mediaPath: imageName,
                sortOrder: 0
            )
        ]
    }

    var distanceText: String {
        String(format: "%.1f km", Double(distanceMeters) / 1000)
    }

    var ratingText: String {
        String(format: "%.1f", rating)
    }

    var priceText: String {
        "¥\(pricePerHour)"
    }

    var facilitiesText: String {
        facilities.map(\.rawValue).joined(separator: "  ")
    }

    var skillLevelText: String {
        skillBands.filter { $0 != .all }.map(\.rawValue).joined(separator: " / ")
    }

    var bookingConnected: Bool {
        if case .connected = bookingState { return true }
        return false
    }

    var bookingCTA: String {
        bookingConnected ? "预订入口" : "入口待接入"
    }

    var bookingMessage: String {
        bookingConnected ? "已打开 \(name) 的预订入口。" : "\(name) 暂未接入真实预订下单，仅保留入口位。"
    }

    var searchIndex: String {
        [name, addressLine, facilitiesText, skillLevelText].joined(separator: " ")
    }
}

enum ArenaMatchStatus: String, CaseIterable, Hashable, Sendable {
    case open
    case almostFull
    case full
    case started
    case finished
    case cancelled

    var allowsJoin: Bool {
        self == .open || self == .almostFull
    }

    var tone: Color {
        switch self {
        case .open: return ReferenceDesign.limeDark
        case .almostFull: return Color(hex: 0xC77B00)
        case .full, .finished, .cancelled: return ReferenceDesign.secondary
        case .started: return ReferenceDesign.ink
        }
    }
}

enum ArenaParticipantRole: String, Hashable, Sendable {
    case host
    case player
}

enum ArenaParticipantStatus: String, Hashable, Sendable {
    case joined
    case left
    case cancelled
}

struct ArenaMatchParticipant: Identifiable, Hashable, Sendable {
    var id: String { "\(matchID.uuidString)-\(userID.uuidString)" }
    let matchID: UUID
    let userID: UUID
    let displayName: String
    let role: ArenaParticipantRole
    var status: ArenaParticipantStatus
    let joinedAt: Date

    static func seed(for match: ArenaMatch) -> [ArenaMatchParticipant] {
        match.memberNames.enumerated().map { offset, name in
            ArenaMatchParticipant(
                matchID: match.id,
                userID: offset == 0 ? match.hostUserID : UUID(uuidString: String(format: "25000000-0000-0000-0000-%012d", offset))!,
                displayName: name,
                role: offset == 0 ? .host : .player,
                status: .joined,
                joinedAt: match.createdAt
            )
        }
    }
}

enum ArenaHostLeaveRule: Equatable {
    case allowed
    case transferRequired
    case cancelMatch
}

enum ArenaMatchDomainService {
    static func hostLeaveRule(for match: ArenaMatch) -> ArenaHostLeaveRule {
        let joinedPlayers = match.participants.filter { $0.status == .joined }
        if joinedPlayers.count <= 1 {
            return .cancelMatch
        }
        return .transferRequired
    }
}

struct ArenaMatch: Identifiable, Hashable, Sendable {
    let id: UUID
    let venueID: UUID
    var courtID: UUID = UUID(uuidString: "26000000-0000-0000-0000-000000000001")!
    var hostUserID: UUID = UUID(uuidString: "27000000-0000-0000-0000-000000000001")!
    var sportType: ArenaSportType = .badminton
    let startAt: Date
    var endAt: Date?
    let name: String
    let venueName: String
    let courtName: String
    let level: String
    var skillMin: Double = 1.0
    var skillMax: Double = 5.0
    let capacity: Int
    var joinedCount: Int
    let hostName: String
    var memberNames: [String]
    let feeText: String
    var price: Int = 0
    var status: ArenaMatchStatus
    var createdAt: Date = Date()
    var participants: [ArenaMatchParticipant] = []
    var userJoined: Bool = false

    var title: String {
        name
    }

    var skillRange: Set<ArenaSkillBand> {
        var result: Set<ArenaSkillBand> = []
        if skillMin <= 2.5 { result.insert(.beginner) }
        if skillMin <= 4.0 && skillMax >= 2.5 { result.insert(.intermediate) }
        if skillMax >= 4.0 { result.insert(.advanced) }
        return result
    }

    var missingCount: Int {
        max(0, capacity - joinedCount)
    }

    var timeText: String {
        startAt.formatted(.dateTime.hour().minute())
    }

    var searchIndex: String {
        [name, venueName, courtName, level, hostName, feeText, status.rawValue].joined(separator: " ")
    }
}

enum ArenaEventRegistrationStatus: Sendable {
    case open
    case waitlist
    case closed

    var label: String {
        switch self {
        case .open: return "报名中"
        case .waitlist: return "候补"
        case .closed: return "截止"
        }
    }

    var tone: Color {
        switch self {
        case .open: return ReferenceDesign.limeDark
        case .waitlist: return Color(hex: 0xC77B00)
        case .closed: return ReferenceDesign.secondary
        }
    }
}

struct ArenaEvent: Identifiable, Hashable, Sendable {
    let id: UUID
    let imageName: String
    let name: String
    let startDate: Date
    let venueName: String
    let registrationCount: Int
    let registrationStatus: ArenaEventRegistrationStatus
    var captureCapability: EventCaptureCapability? = nil

    var dateText: String {
        startDate.formatted(.dateTime.month().day())
    }

    var searchIndex: String {
        [name, venueName, registrationStatus.label].joined(separator: " ")
    }
}

enum EventCaptureMode: String, Codable, CaseIterable, Hashable, Sendable {
    case official
    case personal
    case venue

    var displayName: String {
        switch self {
        case .official: "官方"
        case .personal: "个人"
        case .venue: "场馆"
        }
    }
}

struct EventCaptureCapability: Codable, Hashable, Sendable {
    let modes: Set<EventCaptureMode>
    let autoLiveEnabled: Bool

    var label: String {
        let modeText = modes.sorted { $0.rawValue < $1.rawValue }.map(\.displayName).joined(separator: " / ")
        return "录像：\(modeText) · \(autoLiveEnabled ? "官方直播" : "无自动直播")"
    }
}

enum CaptureReservationStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case reserved
    case preparing
    case ready
    case checkedIn
    case capturing
    case completed
    case cancelled
    case expired
    case failed
}

enum CaptureReservationAccessMethod: String, Codable, CaseIterable, Hashable, Sendable {
    case bookingCredential = "booking_credential"
    case venueQRCode = "venue_qr_code"
    case staffVerified = "staff_verified"
}

struct CaptureReservation: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let userId: UUID
    let venueId: UUID
    let courtId: UUID
    let bookingId: UUID
    let startAt: Date
    let endAt: Date
    var status: CaptureReservationStatus
    let accessMethod: CaptureReservationAccessMethod
    var matchId: UUID? = nil
    var recordingSessionId: UUID? = nil
    var recordingId: UUID? = nil
}

struct CaptureCheckInPayload: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let reservationId: UUID
    let venueId: UUID
    let courtId: UUID
    let validUntil: Date
    let nonce: String
}

struct ArenaBooking: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let userId: UUID
    let venueId: UUID
    let courtId: UUID
    let startAt: Date
    let endAt: Date
    let matchId: UUID?
}

enum ArenaBookingPageState: String, CaseIterable, Hashable, Sendable {
    case normal
    case upcoming
    case readyForCapture
    case capturing
    case completed
    case captureUnavailable

    var title: String {
        switch self {
        case .normal: "Booking"
        case .upcoming: "即将开始"
        case .readyForCapture: "Kwils Capture 已准备好"
        case .capturing: "正在录像"
        case .completed: "录像已完成"
        case .captureUnavailable: "场馆设备不可用"
        }
    }

    var iconName: String {
        switch self {
        case .normal: "calendar"
        case .upcoming: "clock.fill"
        case .readyForCapture: "video.badge.checkmark"
        case .capturing: "record.circle.fill"
        case .completed: "checkmark.seal.fill"
        case .captureUnavailable: "wifi.exclamationmark"
        }
    }
}

enum ShareSessionAccessRole: String, Codable, CaseIterable, Hashable, Sendable {
    case owner
    case invited
    case viewer
}

struct ShareSessionAccess: Identifiable, Codable, Hashable, Sendable {
    var id: String { "\(recordingSessionId.uuidString)-\(userId.uuidString)" }
    let recordingSessionId: UUID
    let userId: UUID
    let role: ShareSessionAccessRole
    let grantedByUserId: UUID
    let grantedAt: Date
}

typealias SessionParticipantAccessRole = ShareSessionAccessRole
typealias SessionParticipantAccess = ShareSessionAccess

struct UpcomingCaptureContext: Identifiable, Codable, Hashable, Sendable {
    var id: UUID { captureReservationId }
    let captureReservationId: UUID
    let bookingId: UUID
    let venueId: UUID
    let courtId: UUID
    let startAt: Date
    let matchId: UUID?
    let venueSupportsCapture: Bool
}

enum VenueCaptureNetworkSimulatorState: String, Codable, CaseIterable, Hashable, Sendable {
    case available
    case offline
    case maintenance
    case reserved
    case disconnectDuringCapture = "disconnect_during_capture"
}

protocol VenueCaptureNetworkProviding: Sendable {
    func health(venueId: UUID, courtId: UUID) async -> VenueEdgeHealthSummary
    func availabilityOverride(venueId: UUID, courtId: UUID) async -> VenueCaptureAvailabilityStatus?
    func assignment(venueId: UUID, courtId: UUID) async -> VenueDeviceAssignment
    func cameraCount(venueId: UUID, courtId: UUID) async -> Int
    func captureDidStart(venueId: UUID, courtId: UUID) async
}

actor VenueCaptureNetworkSimulator: VenueCaptureNetworkProviding {
    private var state: VenueCaptureNetworkSimulatorState
    private let now: @Sendable () -> Date
    private let simulatedCameraCount: Int

    init(
        state: VenueCaptureNetworkSimulatorState = .available,
        cameraCount: Int = 2,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.state = state
        self.simulatedCameraCount = max(1, cameraCount)
        self.now = now
    }

    func health(venueId: UUID, courtId: UUID) -> VenueEdgeHealthSummary {
        let healthState: VenueEdgeHealthState = switch state {
        case .offline: .offline
        case .maintenance: .maintenance
        case .available, .reserved, .disconnectDuringCapture: .available
        }
        return VenueEdgeHealthSummary(
            venueId: venueId,
            courtId: courtId,
            state: healthState,
            checkedAt: now()
        )
    }

    func availabilityOverride(venueId: UUID, courtId: UUID) -> VenueCaptureAvailabilityStatus? {
        state == .reserved ? .reserved : nil
    }

    func assignment(venueId: UUID, courtId: UUID) -> VenueDeviceAssignment {
        VenueDeviceAssignment(
            id: UUID(uuidString: "34000000-0000-0000-0000-\(String(courtId.uuidString.suffix(12)))") ?? UUID(),
            venueId: venueId,
            courtId: courtId,
            deviceId: "edge-\(courtId.uuidString.lowercased().prefix(8))",
            isActive: true
        )
    }

    func cameraCount(venueId: UUID, courtId: UUID) -> Int {
        simulatedCameraCount
    }

    func captureDidStart(venueId: UUID, courtId: UUID) {
        if state == .disconnectDuringCapture {
            state = .offline
        }
    }

    func setState(_ state: VenueCaptureNetworkSimulatorState) {
        self.state = state
    }

    func currentState() -> VenueCaptureNetworkSimulatorState {
        state
    }
}

enum ArenaCaptureRepositoryError: Error, Equatable, Sendable {
    case authenticationRequired
    case capabilityUnavailable
    case unsupportedCourt
    case invalidTimeRange
    case reservationConflict
    case reservationNotFound
    case reservationClosed
    case captureInProgress
    case checkInExpired
    case checkInAlreadyUsed
    case unauthorized
}

protocol ArenaCaptureRepository: Sendable {
    func captureAvailability(
        venueId: UUID,
        courtId: UUID,
        timeRange: ArenaCaptureTimeRange,
        capability: VenueCaptureCapability,
        excludingReservationId: UUID?
    ) async -> VenueCaptureAvailability
    func createReservation(
        userId: UUID,
        venueId: UUID,
        courtId: UUID,
        matchId: UUID?,
        startAt: Date,
        endAt: Date,
        capability: VenueCaptureCapability
    ) async throws -> (ArenaBooking, CaptureReservation)
    func prepareReservation(reservationId: UUID, userId: UUID, capability: VenueCaptureCapability) async throws -> CaptureReservation
    func issueCheckInPayload(reservationId: UUID, userId: UUID) async throws -> CaptureCheckInPayload
    func checkIn(payload: CaptureCheckInPayload, userId: UUID) async throws -> CaptureReservation
    func issueAccessGrant(reservationId: UUID, userId: UUID) async throws -> CaptureAccessGrant
    func validateAccessGrant(
        _ grant: CaptureAccessGrant?,
        context: CaptureContext,
        userId: UUID,
        forNewControlSession: Bool
    ) async throws -> CaptureAccessValidation
    func markActive(reservationId: UUID, userId: UUID, sessionId: UUID) async throws -> CaptureReservation
    func complete(
        reservationId: UUID,
        userId: UUID,
        session: CaptureSessionReference
    ) async throws -> CaptureReservation
    func cancel(reservationId: UUID, userId: UUID) async throws -> CaptureReservation
    func reservation(id: UUID) async -> CaptureReservation?
    func upcomingCaptureContexts(userId: UUID) async -> [UpcomingCaptureContext]
    func sessionReferences(matchId: UUID, userId: UUID) async -> [CaptureSessionReference]
    func grantSessionAccess(
        session: CaptureSessionReference,
        to userId: UUID,
        role: SessionParticipantAccessRole,
        grantedBy ownerId: UUID
    ) async throws
}

actor ArenaCapturePreviewRepository: ArenaCaptureRepository {
    private let now: @Sendable () -> Date
    private let tokenLifetime: TimeInterval
    private let checkInLifetime: TimeInterval
    private let network: any VenueCaptureNetworkProviding
    private var bookings: [UUID: ArenaBooking] = [:]
    private var reservations: [UUID: CaptureReservation] = [:]
    private var checkInPayloads: [UUID: CaptureCheckInPayload] = [:]
    private var consumedCheckInPayloads: Set<UUID> = []
    private var accessGrants: [UUID: CaptureAccessGrant] = [:]
    private var sessions: [UUID: CaptureSessionReference] = [:]
    private var sessionAccess: [String: ShareSessionAccess] = [:]

    init(
        now: @escaping @Sendable () -> Date = { Date() },
        tokenLifetime: TimeInterval = 5 * 60,
        checkInLifetime: TimeInterval = 2 * 60,
        network: any VenueCaptureNetworkProviding = VenueCaptureNetworkSimulator()
    ) {
        self.now = now
        self.tokenLifetime = tokenLifetime
        self.checkInLifetime = checkInLifetime
        self.network = network
    }

    func captureAvailability(
        venueId: UUID,
        courtId: UUID,
        timeRange: ArenaCaptureTimeRange,
        capability: VenueCaptureCapability,
        excludingReservationId: UUID? = nil
    ) async -> VenueCaptureAvailability {
        let status: VenueCaptureAvailabilityStatus
        if !timeRange.isValid || !capability.supported || !capability.supportedCourtIds.contains(courtId) {
            status = .unsupported
        } else if capability.availability == .maintenance {
            status = .maintenance
        } else if capability.availability == .unavailable {
            status = .unsupported
        } else {
            let health = await network.health(venueId: venueId, courtId: courtId)
            if health.state == .offline {
                status = .offline
            } else if health.state == .maintenance {
                status = .maintenance
            } else if let override = await network.availabilityOverride(venueId: venueId, courtId: courtId) {
                status = override
            } else if let conflict = reservations.values.first(where: { reservation in
                reservation.id != excludingReservationId
                    && reservation.venueId == venueId
                    && reservation.courtId == courtId
                    && ![.completed, .cancelled, .expired, .failed].contains(reservation.status)
                    && timeRange.overlaps(ArenaCaptureTimeRange(startAt: reservation.startAt, endAt: reservation.endAt))
            }) {
                status = conflict.status == .capturing ? .occupied : .reserved
            } else {
                status = .available
            }
        }
        return VenueCaptureAvailability(
            venueId: venueId,
            courtId: courtId,
            timeRange: timeRange,
            status: status,
            checkedAt: now()
        )
    }

    func createReservation(
        userId: UUID,
        venueId: UUID,
        courtId: UUID,
        matchId: UUID?,
        startAt: Date,
        endAt: Date,
        capability: VenueCaptureCapability
    ) async throws -> (ArenaBooking, CaptureReservation) {
        let timeRange = ArenaCaptureTimeRange(startAt: startAt, endAt: endAt)
        guard timeRange.isValid else { throw ArenaCaptureRepositoryError.invalidTimeRange }
        let availability = await captureAvailability(
            venueId: venueId,
            courtId: courtId,
            timeRange: timeRange,
            capability: capability,
            excludingReservationId: nil
        )
        switch availability.status {
        case .available:
            break
        case .unsupported:
            throw capability.supportedCourtIds.contains(courtId)
                ? ArenaCaptureRepositoryError.capabilityUnavailable
                : ArenaCaptureRepositoryError.unsupportedCourt
        case .reserved, .occupied:
            throw ArenaCaptureRepositoryError.reservationConflict
        case .offline, .maintenance:
            throw ArenaCaptureRepositoryError.capabilityUnavailable
        }

        let booking = ArenaBooking(
            id: UUID(),
            userId: userId,
            venueId: venueId,
            courtId: courtId,
            startAt: startAt,
            endAt: endAt,
            matchId: matchId
        )
        let reservation = CaptureReservation(
            id: UUID(),
            userId: userId,
            venueId: venueId,
            courtId: courtId,
            bookingId: booking.id,
            startAt: startAt,
            endAt: endAt,
            status: .reserved,
            accessMethod: .bookingCredential,
            matchId: matchId
        )
        bookings[booking.id] = booking
        reservations[reservation.id] = reservation
        return (booking, reservation)
    }

    func prepareReservation(
        reservationId: UUID,
        userId: UUID,
        capability: VenueCaptureCapability
    ) async throws -> CaptureReservation {
        var reservation = try ownedReservation(id: reservationId, userId: userId)
        guard reservation.status == .reserved || reservation.status == .preparing else {
            throw ArenaCaptureRepositoryError.reservationClosed
        }
        reservation.status = .preparing
        reservations[reservation.id] = reservation
        let availability = await captureAvailability(
            venueId: reservation.venueId,
            courtId: reservation.courtId,
            timeRange: ArenaCaptureTimeRange(startAt: reservation.startAt, endAt: reservation.endAt),
            capability: capability,
            excludingReservationId: reservation.id
        )
        guard availability.status == .available else {
            reservation.status = .failed
            reservations[reservation.id] = reservation
            throw ArenaCaptureRepositoryError.capabilityUnavailable
        }
        reservation.status = .ready
        reservations[reservation.id] = reservation
        return reservation
    }

    func issueCheckInPayload(reservationId: UUID, userId: UUID) throws -> CaptureCheckInPayload {
        let reservation = try ownedReservation(id: reservationId, userId: userId)
        guard reservation.status == .ready else {
            throw ArenaCaptureRepositoryError.reservationClosed
        }
        let payload = CaptureCheckInPayload(
            id: UUID(),
            reservationId: reservation.id,
            venueId: reservation.venueId,
            courtId: reservation.courtId,
            validUntil: now().addingTimeInterval(checkInLifetime),
            nonce: UUID().uuidString
        )
        checkInPayloads[payload.id] = payload
        return payload
    }

    func checkIn(payload: CaptureCheckInPayload, userId: UUID) throws -> CaptureReservation {
        guard !consumedCheckInPayloads.contains(payload.id) else {
            throw ArenaCaptureRepositoryError.checkInAlreadyUsed
        }
        guard let serverPayload = checkInPayloads[payload.id], serverPayload == payload else {
            throw ArenaCaptureRepositoryError.unauthorized
        }
        guard now() < payload.validUntil else {
            throw ArenaCaptureRepositoryError.checkInExpired
        }
        var reservation = try ownedReservation(id: payload.reservationId, userId: userId)
        guard reservation.status == .ready,
              reservation.venueId == payload.venueId,
              reservation.courtId == payload.courtId
        else {
            throw ArenaCaptureRepositoryError.reservationClosed
        }
        consumedCheckInPayloads.insert(payload.id)
        reservation.status = .checkedIn
        reservations[reservation.id] = reservation
        return reservation
    }

    func issueAccessGrant(reservationId: UUID, userId: UUID) async throws -> CaptureAccessGrant {
        let reservation = try ownedReservation(id: reservationId, userId: userId)
        guard reservation.status == .checkedIn else {
            throw ArenaCaptureRepositoryError.reservationClosed
        }
        let assignment = await network.assignment(venueId: reservation.venueId, courtId: reservation.courtId)
        guard assignment.isActive else { throw ArenaCaptureRepositoryError.capabilityUnavailable }
        let issuedAt = now()
        let grant = CaptureAccessGrant(
            id: UUID(),
            reservationId: reservation.id,
            userId: userId,
            venueId: reservation.venueId,
            courtId: reservation.courtId,
            deviceId: assignment.deviceId,
            issuedAt: issuedAt,
            expiresAt: issuedAt.addingTimeInterval(tokenLifetime),
            scopes: [.discover, .preview, .record],
            nonce: UUID().uuidString
        )
        accessGrants[grant.id] = grant
        return grant
    }

    func validateAccessGrant(
        _ grant: CaptureAccessGrant?,
        context: CaptureContext,
        userId: UUID,
        forNewControlSession: Bool
    ) async throws -> CaptureAccessValidation {
        if context.devicePreference == .phone { return .phone }
        guard let grant,
              accessGrants[grant.id] == grant,
              context.captureAccessReference == grant.reference,
              context.captureReservationId == grant.reservationId,
              context.venueId == grant.venueId,
              context.courtId == grant.courtId,
              grant.userId == userId,
              grant.scopes.contains(.discover),
              grant.scopes.contains(.record)
        else {
            throw CaptureAccessError.unauthorized
        }
        let reservation = try ownedReservation(id: grant.reservationId, userId: userId)
        if forNewControlSession {
            guard reservation.status == .checkedIn else {
                throw CaptureAccessError.reservationNotReady
            }
            guard grant.allowsNewControlSession(at: now()) else {
                throw CaptureAccessError.tokenExpired
            }
        } else {
            guard reservation.status == .checkedIn || reservation.status == .capturing else {
                throw CaptureAccessError.reservationNotReady
            }
        }
        let health = await network.health(venueId: grant.venueId, courtId: grant.courtId)
        switch health.state {
        case .offline: throw CaptureAccessError.deviceOffline
        case .maintenance: throw CaptureAccessError.deviceMaintenance
        case .available: break
        }
        if await network.availabilityOverride(venueId: grant.venueId, courtId: grant.courtId) == .reserved {
            throw CaptureAccessError.captureReserved
        }
        return .venueCamera(cameraCount: await network.cameraCount(venueId: grant.venueId, courtId: grant.courtId))
    }

    func markActive(reservationId: UUID, userId: UUID, sessionId: UUID) async throws -> CaptureReservation {
        var reservation = try ownedReservation(id: reservationId, userId: userId)
        guard reservation.status == .checkedIn || reservation.status == .capturing else {
            throw ArenaCaptureRepositoryError.reservationClosed
        }
        reservation.status = .capturing
        reservation.recordingSessionId = sessionId
        reservations[reservation.id] = reservation
        await network.captureDidStart(venueId: reservation.venueId, courtId: reservation.courtId)
        return reservation
    }

    func complete(
        reservationId: UUID,
        userId: UUID,
        session: CaptureSessionReference
    ) throws -> CaptureReservation {
        var reservation = try ownedReservation(id: reservationId, userId: userId)
        guard reservation.status == .capturing else {
            throw ArenaCaptureRepositoryError.reservationClosed
        }
        reservation.status = .completed
        reservation.recordingSessionId = session.recordingSessionId
        reservation.recordingId = session.recordingId
        reservations[reservation.id] = reservation
        sessions[session.recordingSessionId] = session
        let ownerAccess = ShareSessionAccess(
            recordingSessionId: session.recordingSessionId,
            userId: userId,
            role: .owner,
            grantedByUserId: userId,
            grantedAt: now()
        )
        sessionAccess[ownerAccess.id] = ownerAccess
        return reservation
    }

    func cancel(reservationId: UUID, userId: UUID) throws -> CaptureReservation {
        var reservation = try ownedReservation(id: reservationId, userId: userId)
        guard reservation.status != .capturing else {
            throw ArenaCaptureRepositoryError.captureInProgress
        }
        guard ![.completed, .cancelled, .expired].contains(reservation.status) else {
            throw ArenaCaptureRepositoryError.reservationClosed
        }
        reservation.status = .cancelled
        reservations[reservation.id] = reservation
        return reservation
    }

    func reservation(id: UUID) -> CaptureReservation? {
        reservations[id]
    }

    func upcomingCaptureContexts(userId: UUID) -> [UpcomingCaptureContext] {
        reservations.values
            .filter { $0.userId == userId && [.reserved, .preparing, .ready, .checkedIn, .capturing].contains($0.status) }
            .sorted { $0.startAt < $1.startAt }
            .map {
                UpcomingCaptureContext(
                    captureReservationId: $0.id,
                    bookingId: $0.bookingId,
                    venueId: $0.venueId,
                    courtId: $0.courtId,
                    startAt: $0.startAt,
                    matchId: $0.matchId,
                    venueSupportsCapture: true
                )
            }
    }

    func sessionReferences(matchId: UUID, userId: UUID) -> [CaptureSessionReference] {
        sessions.values.filter { session in
            session.context.matchId == matchId
                && sessionAccess["\(session.recordingSessionId.uuidString)-\(userId.uuidString)"] != nil
        }
    }

    func grantSessionAccess(
        session: CaptureSessionReference,
        to userId: UUID,
        role: SessionParticipantAccessRole,
        grantedBy ownerId: UUID
    ) throws {
        let ownerKey = "\(session.recordingSessionId.uuidString)-\(ownerId.uuidString)"
        guard sessions[session.recordingSessionId] == session,
              sessionAccess[ownerKey]?.role == .owner
        else {
            throw ArenaCaptureRepositoryError.unauthorized
        }
        let access = ShareSessionAccess(
            recordingSessionId: session.recordingSessionId,
            userId: userId,
            role: role,
            grantedByUserId: ownerId,
            grantedAt: now()
        )
        sessionAccess[access.id] = access
    }

    private func ownedReservation(id: UUID, userId: UUID) throws -> CaptureReservation {
        guard let reservation = reservations[id] else {
            throw ArenaCaptureRepositoryError.reservationNotFound
        }
        guard reservation.userId == userId else {
            throw ArenaCaptureRepositoryError.unauthorized
        }
        return reservation
    }
}

@MainActor
@Observable
final class ArenaCaptureFlowModel {
    private let repository: any ArenaCaptureRepository
    private let networkSimulator: VenueCaptureNetworkSimulator?
    private let postCheckInSimulatorState: VenueCaptureNetworkSimulatorState?
    private(set) var currentUser: ArenaUser?
    private let venueCaptureEnabled: Bool
    private var currentCapability: VenueCaptureCapability?

    var isCaptureFlowEnabled: Bool { venueCaptureEnabled }

    var currentBooking: ArenaBooking?
    var currentReservation: CaptureReservation?
    var currentSessionReference: CaptureSessionReference?
    var currentAvailability: VenueCaptureAvailability?
    var currentReadiness: CaptureReadiness?
    var lastError: CaptureAccessError?
    var notice: String?
    private(set) var pendingAccessGrant: CaptureAccessGrant?
    var pendingAccessToken: CaptureAccessToken? { pendingAccessGrant }

    init(
        repository: (any ArenaCaptureRepository)? = nil,
        networkSimulator: VenueCaptureNetworkSimulator? = nil,
        currentUser: ArenaUser? = nil,
        featureFlags: FeatureFlagConfiguration = .releaseDefault,
        venueCaptureEnabled: Bool? = nil,
        hasRealBackend: Bool = ArenaDemoPolicy.hasRealBackend,
        demoDataEnabled: Bool = ArenaDemoPolicy.isDemoDataEnabled
    ) {
        #if DEBUG
        let requestedPreviewState = ProcessInfo.processInfo.environment["KWILS_ARENA_EDGE_STATE"]
        let previewState: VenueCaptureNetworkSimulatorState = switch requestedPreviewState {
        case "offline": .available
        case "maintenance": .maintenance
        case "reserved": .reserved
        case "disconnect_during_capture": .disconnectDuringCapture
        default: .available
        }
        let postCheckInState: VenueCaptureNetworkSimulatorState? = requestedPreviewState == "offline" ? .offline : nil
        let simulator = networkSimulator ?? VenueCaptureNetworkSimulator(state: previewState)
        let tokenLifetime: TimeInterval = ProcessInfo.processInfo.environment["KWILS_ARENA_ACCESS_EXPIRED"] == "1" ? -1 : 5 * 60
        let flagOrDemoEnabled = featureFlags.isEnabled(.venueCapture) || demoDataEnabled
        #else
        let simulator = networkSimulator ?? VenueCaptureNetworkSimulator()
        let tokenLifetime: TimeInterval = 5 * 60
        let postCheckInState: VenueCaptureNetworkSimulatorState? = nil
        let flagOrDemoEnabled = featureFlags.isEnabled(.venueCapture)
        #endif
        self.networkSimulator = repository == nil ? simulator : networkSimulator
        self.postCheckInSimulatorState = postCheckInState
        self.repository = repository ?? ArenaCapturePreviewRepository(
            tokenLifetime: tokenLifetime,
            network: simulator
        )
        self.currentUser = currentUser
        self.venueCaptureEnabled = venueCaptureEnabled ?? ArenaDemoPolicy.isCaptureFlowAllowed(
            venueCaptureFlagEnabled: flagOrDemoEnabled,
            hasRealBackend: hasRealBackend,
            isDemoDataEnabled: demoDataEnabled
        )
    }

    var bookingPageState: ArenaBookingPageState {
        if lastError != nil { return .captureUnavailable }
        guard let reservation = currentReservation else { return .normal }
        switch reservation.status {
        case .reserved, .preparing, .ready:
            return reservation.startAt.timeIntervalSinceNow <= 24 * 60 * 60 ? .upcoming : .normal
        case .checkedIn:
            return .readyForCapture
        case .capturing:
            return .capturing
        case .completed:
            return .completed
        case .cancelled, .expired, .failed:
            return .captureUnavailable
        }
    }

    var bookingSummary: String {
        guard let booking = currentBooking else { return "暂无 Capture 预约" }
        return "\(booking.startAt.formatted(.dateTime.hour().minute())) · Court \(booking.courtId.uuidString.prefix(6))"
    }

    var bookingStatusMessage: String {
        if !venueCaptureEnabled {
            return "场馆录像与签到服务即将开放，暂不支持场馆设备控制。"
        }
        if let lastError {
            switch lastError {
            case .deviceOffline: return "场馆 Camera offline，可重连或使用手机继续。"
            case .deviceDisconnected: return "场馆 Camera disconnected，可重连或使用手机继续。"
            case .tokenExpired: return "短期 Capture Access 已过期，请重新 Check In。"
            case .reservationMissing: return "没有有效 Capture Reservation。"
            case .reservationNotReady: return "Capture Reservation 尚未 ready。"
            case .unauthorized: return "当前账号无权控制此场地设备。"
            case .deviceMaintenance: return "当前录像设备暂不可用。"
            case .captureReserved: return "该时段 Kwils Capture 已被预留。"
            case .checkInExpired: return "Check-In Code 已过期，请重新获取。"
            case .checkInAlreadyUsed: return "Check-In Code 已使用。"
            }
        }
        switch bookingPageState {
        case .normal: return "预约已建立，临近开场后可 Check In。"
        case .upcoming: return "到场后 Check In，Arena 将申请短期 Capture Access。"
        case .readyForCapture: return "Kwils Capture 已准备好。设备控制仍由 Record 预检。"
        case .capturing: return "录像由 Record 管理；离开 Arena 不影响本地录制。"
        case .completed: return "录像已完成，可进入 Session Detail。"
        case .captureUnavailable: return "Capture 当前不可用，但 Booking 页面仍可操作。"
        }
    }

    func currentVenue(in venues: [ArenaVenue]) -> ArenaVenue? {
        guard let venueId = currentBooking?.venueId else { return nil }
        return venues.first { $0.id == venueId }
    }

    func currentCourtName(in venue: ArenaVenue) -> String {
        guard let courtId = currentBooking?.courtId else { return "--" }
        return venue.resolvedCourts.first { $0.id == courtId }?.name ?? "Court"
    }

    var availabilityMessage: String {
        currentAvailability?.consumerLabel ?? "正在检查 Kwils Capture 可用性"
    }

    func refreshAvailability(venue: ArenaVenue, courtID: UUID) async {
        guard let capability = venue.captureCapability else {
            currentAvailability = VenueCaptureAvailability(
                venueId: venue.id,
                courtId: courtID,
                timeRange: previewTimeRange(),
                status: .unsupported,
                checkedAt: Date()
            )
            currentReadiness = currentAvailability.map {
                CaptureReadiness.evaluate(availability: $0, reservation: currentReservation)
            }
            return
        }
        let availability = await repository.captureAvailability(
            venueId: venue.id,
            courtId: courtID,
            timeRange: previewTimeRange(),
            capability: capability,
            excludingReservationId: currentReservation?.id
        )
        currentAvailability = availability
        currentReadiness = CaptureReadiness.evaluate(
            availability: availability,
            reservation: currentReservation
        )
    }

    func createPreviewBooking(venue: ArenaVenue, courtID: UUID, matchID: UUID? = nil) async {
        guard venueCaptureEnabled else {
            notice = "场馆预约与签到服务即将开放，暂不支持创建预约。"
            return
        }
        guard let currentUser else {
            notice = "请先登录后建立 Capture Reservation。"
            return
        }
        guard let capability = venue.captureCapability else {
            notice = "该场馆没有可验证的 VenueCaptureCapability。"
            return
        }
        let timeRange = previewTimeRange()
        await refreshAvailability(venue: venue, courtID: courtID)
        guard currentAvailability?.isBookable == true else {
            notice = currentAvailability?.consumerLabel ?? "当前无法验证 Kwils Capture 可用性。"
            return
        }
        do {
            let result = try await repository.createReservation(
                userId: currentUser.id,
                venueId: venue.id,
                courtId: courtID,
                matchId: matchID,
                startAt: timeRange.startAt,
                endAt: timeRange.endAt,
                capability: capability
            )
            currentBooking = result.0
            currentCapability = capability
            currentReservation = try await repository.prepareReservation(
                reservationId: result.1.id,
                userId: currentUser.id,
                capability: capability
            )
            currentSessionReference = nil
            currentReadiness = currentAvailability.map {
                CaptureReadiness.evaluate(availability: $0, reservation: currentReservation)
            }
            lastError = nil
            notice = "测试预约已建立；未发生真实下单或支付。"
        } catch {
            notice = Self.message(for: error)
        }
    }

    func checkIn() async {
        guard venueCaptureEnabled else {
            lastError = .reservationNotReady
            notice = "场馆签到服务尚未开放，无法完成签到。"
            return
        }
        guard let currentUser, let reservation = currentReservation else { return }
        do {
            let payload = try await repository.issueCheckInPayload(
                reservationId: reservation.id,
                userId: currentUser.id
            )
            currentReservation = try await repository.checkIn(payload: payload, userId: currentUser.id)
            if let postCheckInSimulatorState {
                await networkSimulator?.setState(postCheckInSimulatorState)
            }
            currentReadiness = currentAvailability.map {
                CaptureReadiness.evaluate(availability: $0, reservation: currentReservation)
            }
            lastError = nil
        } catch ArenaCaptureRepositoryError.checkInExpired {
            lastError = .checkInExpired
        } catch ArenaCaptureRepositoryError.checkInAlreadyUsed {
            lastError = .checkInAlreadyUsed
        } catch {
            notice = Self.message(for: error)
        }
    }

    func prepareVenueCaptureRoute() async -> AppRoute? {
        guard venueCaptureEnabled else {
            lastError = .reservationNotReady
            notice = "场馆录像服务尚未开放，请在开放后完成签到再开录。"
            return nil
        }
        guard let currentUser, let reservation = currentReservation else {
            lastError = .reservationMissing
            return nil
        }
        do {
            let grant = try await repository.issueAccessGrant(
                reservationId: reservation.id,
                userId: currentUser.id
            )
            let context = makeContext(preference: .venueCamera, accessReference: grant.reference)
            _ = try await repository.validateAccessGrant(
                grant,
                context: context,
                userId: currentUser.id,
                forNewControlSession: true
            )
            pendingAccessGrant = grant
            lastError = nil
            return .record(context: context)
        } catch let error as CaptureAccessError {
            lastError = error
            return nil
        } catch {
            lastError = .reservationNotReady
            notice = Self.message(for: error)
            return nil
        }
    }

    func preparePhoneFallbackRoute() -> AppRoute? {
        guard currentReservation != nil else {
            lastError = .reservationMissing
            return nil
        }
        pendingAccessGrant = nil
        lastError = nil
        return .record(context: makeContext(preference: .phone, accessReference: nil))
    }

    func validateForRecord(
        context: CaptureContext,
        token: CaptureAccessToken?
    ) async throws -> CaptureAccessValidation {
        do {
            if context.devicePreference != .phone, !venueCaptureEnabled {
                throw CaptureAccessError.reservationNotReady
            }
            guard let currentUser else { throw CaptureAccessError.unauthorized }
            if context.devicePreference != .phone, currentReservation == nil {
                throw CaptureAccessError.reservationMissing
            }
            return try await repository.validateAccessGrant(
                token,
                context: context,
                userId: currentUser.id,
                forNewControlSession: true
            )
        } catch let error as CaptureAccessError {
            lastError = error
            throw error
        }
    }

    func markCaptureStarted(sessionId: UUID, context: CaptureContext) async {
        guard let currentUser, let reservationId = context.captureReservationId else { return }
        do {
            currentReservation = try await repository.markActive(
                reservationId: reservationId,
                userId: currentUser.id,
                sessionId: sessionId
            )
        } catch {
            notice = Self.message(for: error)
        }
    }

    func completeCapture(_ session: CaptureSessionReference) async {
        guard let currentUser, let reservationId = session.context.captureReservationId else { return }
        do {
            if currentReservation?.status == .checkedIn {
                currentReservation = try await repository.markActive(
                    reservationId: reservationId,
                    userId: currentUser.id,
                    sessionId: session.recordingSessionId
                )
            }
            currentReservation = try await repository.complete(
                reservationId: reservationId,
                userId: currentUser.id,
                session: session
            )
            currentSessionReference = session
            pendingAccessGrant = nil
            lastError = nil
        } catch {
            notice = Self.message(for: error)
        }
    }

    func reconnectVenueCamera() async {
        guard let reservation = currentReservation,
              let capability = currentCapability
        else {
            notice = "无法重新检测当前场地，请稍后重试。"
            return
        }
        currentAvailability = await repository.captureAvailability(
            venueId: reservation.venueId,
            courtId: reservation.courtId,
            timeRange: ArenaCaptureTimeRange(startAt: reservation.startAt, endAt: reservation.endAt),
            capability: capability,
            excludingReservationId: reservation.id
        )
        if currentAvailability?.status == .available {
            lastError = nil
            notice = "重新检测完成；Record 开始前仍会再次验证访问。"
        } else {
            notice = currentAvailability?.consumerLabel ?? "当前录像设备暂不可用。"
        }
    }

    func setEdgeState(_ state: VenueCaptureNetworkSimulatorState) async {
        await networkSimulator?.setState(state)
    }

    /// 登录态变化时调用。切换或退出账号时清掉上一个账号的预约上下文，避免串号。
    func updateCurrentUser(_ user: ArenaUser?) {
        guard user?.id != currentUser?.id else {
            currentUser = user
            return
        }
        currentUser = user
        currentBooking = nil
        currentReservation = nil
        currentSessionReference = nil
        currentAvailability = nil
        currentReadiness = nil
        currentCapability = nil
        pendingAccessGrant = nil
        lastError = nil
    }

    func abandonCapture() {
        pendingAccessGrant = nil
        lastError = nil
        notice = "已放弃本次录像；Booking 与既有 Session 不会被静默删除。"
    }

    func cancelBooking() async {
        guard let currentUser, let reservation = currentReservation else { return }
        do {
            currentReservation = try await repository.cancel(
                reservationId: reservation.id,
                userId: currentUser.id
            )
            pendingAccessGrant = nil
        } catch ArenaCaptureRepositoryError.captureInProgress {
            notice = "录像已开始，必须先在 Record 正常结束并保留 Session。"
        } catch {
            notice = Self.message(for: error)
        }
    }

    func upcomingCaptureContexts() async -> [UpcomingCaptureContext] {
        guard let currentUser else { return [] }
        return await repository.upcomingCaptureContexts(userId: currentUser.id)
    }

    private func makeContext(
        preference: CaptureDevicePreference,
        accessReference: CaptureAccessReference?
    ) -> CaptureContext {
        CaptureContext(
            sessionIntent: currentBooking?.matchId == nil ? .venueSession : .match,
            sportType: .badminton,
            venueId: currentBooking?.venueId,
            courtId: currentBooking?.courtId,
            matchId: currentBooking?.matchId,
            bookingId: currentBooking?.id,
            captureReservationId: currentReservation?.id,
            captureAccessReference: accessReference,
            requestedCameraMode: currentBooking?.matchId == nil ? .record : .match,
            devicePreference: preference,
            source: .arena
        )
    }

    private func previewTimeRange() -> ArenaCaptureTimeRange {
        let startAt = Date().addingTimeInterval(15 * 60)
        return ArenaCaptureTimeRange(startAt: startAt, endAt: startAt.addingTimeInterval(90 * 60))
    }

    private static func message(for error: Error) -> String {
        switch error {
        case ArenaCaptureRepositoryError.reservationConflict:
            return "同一 Court 同一时段已有 Capture Reservation，服务器拒绝冲突。"
        case ArenaCaptureRepositoryError.unsupportedCourt:
            return "该场地不在 supportedCourtIds 中。"
        case ArenaCaptureRepositoryError.capabilityUnavailable:
            return "当前录像设备暂不可用。"
        case ArenaCaptureRepositoryError.invalidTimeRange:
            return "Capture 时段无效。"
        case ArenaCaptureRepositoryError.authenticationRequired:
            return "请先登录。"
        case ArenaCaptureRepositoryError.unauthorized:
            return "当前账号没有操作此 Reservation 的权限。"
        case ArenaCaptureRepositoryError.checkInExpired:
            return "Check-In Code 已过期，请重新获取。"
        case ArenaCaptureRepositoryError.checkInAlreadyUsed:
            return "Check-In Code 已使用。"
        case ArenaCaptureRepositoryError.captureInProgress:
            return "录像已开始，必须先结束并保留 RecordingSession。"
        default:
            return "Capture Reservation 操作失败，请重试。"
        }
    }
}

struct ArenaCityContent: Sendable {
    let sourceLabel: String
    let venues: [ArenaVenue]
    var matches: [ArenaMatch]
    let events: [ArenaEvent]

    static let empty = ArenaCityContent(sourceLabel: "空数据", venues: [], matches: [], events: [])
    static let comingSoon = ArenaCityContent(sourceLabel: "即将开放", venues: [], matches: [], events: [])
}

private struct ArenaFilterSheet: View {
    @Binding var venueFilters: VenueFilter
    @Binding var matchFilters: MatchFilter
    @Binding var levelSelfAssessment: Int?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                #if DEBUG
                if ArenaDemoPolicy.isDemoDataEnabled {
                    ArenaLevelMatchingSection(
                        selfAssessment: $levelSelfAssessment,
                        matchLevel: $matchFilters.level,
                        source: .demo
                    )
                }
                #endif

                Section("Venue · 距离") {
                    Picker("最大距离", selection: $venueFilters.distanceKilometers) {
                        Text("3 km").tag(3)
                        Text("5 km").tag(5)
                        Text("10 km").tag(10)
                    }
                }

                Section("Venue · 价格") {
                    Picker("最高价格", selection: $venueFilters.maxPriceFrom) {
                        Text("¥80").tag(80)
                        Text("¥120").tag(120)
                        Text("¥160").tag(160)
                    }
                }

                Section("Venue · 评分") {
                    Picker("最低评分", selection: $venueFilters.minimumRating) {
                        Text("4.0").tag(4.0)
                        Text("4.5").tag(4.5)
                        Text("4.7").tag(4.7)
                    }
                }

                Section("营业状态") {
                    Toggle("仅看营业中", isOn: $venueFilters.openNow)
                }

                Section("设施") {
                    ForEach(ArenaVenueFacility.allCases, id: \.self) { facility in
                        Toggle(
                            facility.rawValue,
                            isOn: Binding(
                                get: { venueFilters.facilities.contains(facility) },
                                set: { enabled in
                                    if enabled {
                                        venueFilters.facilities.insert(facility)
                                    } else {
                                        venueFilters.facilities.remove(facility)
                                    }
                                }
                            )
                        )
                    }
                }

                Section("Match · 可加入") {
                    Toggle("只看可加入球局", isOn: $matchFilters.availableOnly)
                }

                Section("Match · 费用") {
                    Picker("最高费用", selection: $matchFilters.maxPrice) {
                        Text("¥80").tag(80)
                        Text("¥120").tag(120)
                        Text("¥160").tag(160)
                    }
                }

                Section("Kwils Supported") {
                    Toggle("仅看支持 Kwils 录像设备", isOn: $venueFilters.kwilsSupported)
                }
            }
            .navigationTitle("筛选")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}

private struct ArenaCityPickerSheet: View {
    let cities: [ArenaCity]
    let selectedCityID: String
    let onSelect: (ArenaCity) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(cities) { city in
                Button {
                    onSelect(city)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(city.name)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(ReferenceDesign.ink)
                            Text("Arena 仍可在拒绝定位后按城市工作")
                                .font(.system(size: 10))
                                .foregroundStyle(ReferenceDesign.secondary)
                        }
                        Spacer()
                        if city.id == selectedCityID {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(ReferenceDesign.limeDark)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("手动城市")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

enum ArenaFixtures {
    static func previewCaptureCapability(
        venueID: UUID,
        availability: VenueCaptureCapabilityStatus = .available
    ) -> VenueCaptureCapability {
        VenueCaptureCapability(
            venueId: venueID,
            supported: true,
            supportedCourtIds: [ArenaVenue.previewCourtID(venueID: venueID, index: 0)],
            captureMode: .venueManaged,
            cameraCount: 2,
            availability: availability,
            requiresBooking: true,
            supportsMultiCamera: true,
            supportsLivePreview: true
        )
    }

    static let supportedCities: [ArenaCity] = [
        ArenaCity(
            id: "shanghai-pudong",
            name: "上海市 浦东新区",
            shortName: "浦东",
            coordinate: ArenaCoordinate(latitude: 31.2304, longitude: 121.5447)
        ),
        ArenaCity(
            id: "shanghai-zhangjiang",
            name: "上海市 张江",
            shortName: "张江",
            coordinate: ArenaCoordinate(latitude: 31.2053, longitude: 121.6054)
        ),
        ArenaCity(
            id: "shenzhen-nanshan",
            name: "深圳市 南山区",
            shortName: "南山",
            coordinate: ArenaCoordinate(latitude: 22.5405, longitude: 113.9345)
        )
    ]

    static let cityContent: [String: ArenaCityContent] = {
        let now = Date()
        let calendar = Calendar(identifier: .gregorian)

        let pudongVenues = [
            ArenaVenue(
                id: UUID(uuidString: "21000000-0000-0000-0000-000000000001")!,
                cityID: "shanghai-pudong",
                imageName: "arena_venue_01",
                name: "浦东羽动体育中心",
                addressLine: "浦东新区梅园路 88 号",
                coordinate: ArenaCoordinate(latitude: 31.2292, longitude: 121.5481),
                distanceMeters: 1200,
                rating: 4.8,
                pricePerHour: 88,
                hoursText: "06:00–23:30",
                isOpenNow: true,
                facilities: [.airConditioning, .shower, .parking, .racketRental],
                skillBands: [.intermediate, .advanced],
                bookingState: .connected,
                captureCapability: previewCaptureCapability(
                    venueID: UUID(uuidString: "21000000-0000-0000-0000-000000000001")!
                )
            ),
            ArenaVenue(
                id: UUID(uuidString: "21000000-0000-0000-0000-000000000002")!,
                cityID: "shanghai-pudong",
                imageName: "arena_venue_02",
                name: "源深体育中心羽毛球馆",
                addressLine: "浦东新区张杨路 1458 号",
                coordinate: ArenaCoordinate(latitude: 31.2357, longitude: 121.5375),
                distanceMeters: 2300,
                rating: 4.7,
                pricePerHour: 72,
                hoursText: "07:00–22:30",
                isOpenNow: true,
                facilities: [.airConditioning, .shower, .parking, .lockerRoom],
                skillBands: [.beginner, .intermediate],
                bookingState: .waitingIntegration
            ),
            ArenaVenue(
                id: UUID(uuidString: "21000000-0000-0000-0000-000000000003")!,
                cityID: "shanghai-pudong",
                imageName: "arena_venue_03",
                name: "张江羽毛球运动馆",
                addressLine: "张江高科祖冲之路 168 号",
                coordinate: ArenaCoordinate(latitude: 31.2107, longitude: 121.6056),
                distanceMeters: 3600,
                rating: 4.6,
                pricePerHour: 68,
                hoursText: "08:00–22:00",
                isOpenNow: true,
                facilities: [.airConditioning, .parking, .lockerRoom, .racketRental],
                skillBands: [.beginner, .intermediate],
                bookingState: .waitingIntegration,
                captureCapability: previewCaptureCapability(
                    venueID: UUID(uuidString: "21000000-0000-0000-0000-000000000003")!,
                    availability: .limited
                )
            )
        ]

        let pudongMatches = [
            ArenaMatch(
                id: UUID(uuidString: "22000000-0000-0000-0000-000000000001")!,
                venueID: pudongVenues[0].id,
                startAt: calendar.date(bySettingHour: 19, minute: 30, second: 0, of: now) ?? now,
                name: "今晚双打快节奏局",
                venueName: pudongVenues[0].name,
                courtName: "12 号场",
                level: "Lv.4.0+",
                skillMin: 4.0,
                skillMax: 7.0,
                capacity: 4,
                joinedCount: 3,
                hostName: "Leon",
                memberNames: ["Leon", "Mia", "Chen"],
                feeText: "¥58 / 人",
                status: .almostFull
            ),
            ArenaMatch(
                id: UUID(uuidString: "22000000-0000-0000-0000-000000000002")!,
                venueID: pudongVenues[1].id,
                startAt: calendar.date(bySettingHour: 20, minute: 0, second: 0, of: now) ?? now,
                name: "周四中级轮转局",
                venueName: pudongVenues[1].name,
                courtName: "08 号场",
                level: "Lv.2.5–4.0",
                skillMin: 2.5,
                skillMax: 4.0,
                capacity: 6,
                joinedCount: 4,
                hostName: "Iris",
                memberNames: ["Iris", "Derek", "Faye", "Jun"],
                feeText: "AA",
                status: .open
            ),
            ArenaMatch(
                id: UUID(uuidString: "22000000-0000-0000-0000-000000000003")!,
                venueID: pudongVenues[2].id,
                startAt: calendar.date(bySettingHour: 21, minute: 0, second: 0, of: now) ?? now,
                name: "新手友好提升局",
                venueName: pudongVenues[2].name,
                courtName: "05 号场",
                level: "Lv.1.0–2.5",
                skillMin: 1.0,
                skillMax: 2.5,
                capacity: 6,
                joinedCount: 6,
                hostName: "Luna",
                memberNames: ["Luna", "Bo", "Yuki", "Han", "Tao", "Ming"],
                feeText: "¥35 / 人",
                status: .full
            )
        ]

        let pudongEvents = [
            ArenaEvent(
                id: UUID(uuidString: "23000000-0000-0000-0000-000000000001")!,
                imageName: "arena_event_01",
                name: "浦东业余羽毛球公开赛",
                startDate: calendar.date(from: DateComponents(year: 2026, month: 8, day: 16)) ?? now,
                venueName: pudongVenues[0].name,
                registrationCount: 128,
                registrationStatus: .open,
                captureCapability: EventCaptureCapability(
                    modes: [.official, .personal],
                    autoLiveEnabled: false
                )
            ),
            ArenaEvent(
                id: UUID(uuidString: "23000000-0000-0000-0000-000000000002")!,
                imageName: "arena_event_02",
                name: "张江杯团体对抗赛",
                startDate: calendar.date(from: DateComponents(year: 2026, month: 8, day: 23)) ?? now,
                venueName: pudongVenues[2].name,
                registrationCount: 86,
                registrationStatus: .waitlist,
                captureCapability: EventCaptureCapability(
                    modes: [.personal, .venue],
                    autoLiveEnabled: false
                )
            ),
            ArenaEvent(
                id: UUID(uuidString: "23000000-0000-0000-0000-000000000003")!,
                imageName: "arena_event_03",
                name: "Kwils 城市联赛 · 浦东站",
                startDate: calendar.date(from: DateComponents(year: 2026, month: 8, day: 30)) ?? now,
                venueName: pudongVenues[1].name,
                registrationCount: 64,
                registrationStatus: .closed
            )
        ]

        let zhangjiangVenues = [
            ArenaVenue(
                id: UUID(uuidString: "21000000-0000-0000-0000-000000000101")!,
                cityID: "shanghai-zhangjiang",
                imageName: "arena_venue_03",
                name: "张江科创羽毛球中心",
                addressLine: "张江高科碧波路 518 号",
                coordinate: ArenaCoordinate(latitude: 31.2071, longitude: 121.5997),
                distanceMeters: 900,
                rating: 4.7,
                pricePerHour: 76,
                hoursText: "07:00–23:00",
                isOpenNow: true,
                facilities: [.airConditioning, .parking, .lockerRoom, .cafe],
                skillBands: [.intermediate, .advanced],
                bookingState: .connected,
                captureCapability: previewCaptureCapability(
                    venueID: UUID(uuidString: "21000000-0000-0000-0000-000000000101")!
                )
            ),
            ArenaVenue(
                id: UUID(uuidString: "21000000-0000-0000-0000-000000000102")!,
                cityID: "shanghai-zhangjiang",
                imageName: "arena_venue_02",
                name: "祖冲之运动工场",
                addressLine: "祖冲之路 899 号",
                coordinate: ArenaCoordinate(latitude: 31.2028, longitude: 121.6124),
                distanceMeters: 1700,
                rating: 4.5,
                pricePerHour: 64,
                hoursText: "08:00–22:00",
                isOpenNow: true,
                facilities: [.airConditioning, .shower, .parking],
                skillBands: [.beginner, .intermediate],
                bookingState: .waitingIntegration
            )
        ]

        let zhangjiangMatches = [
            ArenaMatch(
                id: UUID(uuidString: "22000000-0000-0000-0000-000000000101")!,
                venueID: zhangjiangVenues[0].id,
                startAt: calendar.date(bySettingHour: 19, minute: 0, second: 0, of: now) ?? now,
                name: "研发园晚间对抗局",
                venueName: zhangjiangVenues[0].name,
                courtName: "03 号场",
                level: "Lv.3.5–4.5",
                skillMin: 3.5,
                skillMax: 4.5,
                capacity: 4,
                joinedCount: 2,
                hostName: "Eric",
                memberNames: ["Eric", "Qin"],
                feeText: "¥48 / 人",
                status: .open
            )
        ]

        let shenzhenVenues = [
            ArenaVenue(
                id: UUID(uuidString: "21000000-0000-0000-0000-000000000201")!,
                cityID: "shenzhen-nanshan",
                imageName: "arena_venue_01",
                name: "南山深体羽球馆",
                addressLine: "南山区科苑南路 66 号",
                coordinate: ArenaCoordinate(latitude: 22.5336, longitude: 113.9304),
                distanceMeters: 1500,
                rating: 4.8,
                pricePerHour: 92,
                hoursText: "06:30–23:00",
                isOpenNow: true,
                facilities: [.airConditioning, .shower, .parking, .lockerRoom],
                skillBands: [.intermediate, .advanced],
                bookingState: .connected,
                captureCapability: previewCaptureCapability(
                    venueID: UUID(uuidString: "21000000-0000-0000-0000-000000000201")!
                )
            )
        ]

        let shenzhenMatches = [
            ArenaMatch(
                id: UUID(uuidString: "22000000-0000-0000-0000-000000000201")!,
                venueID: shenzhenVenues[0].id,
                startAt: calendar.date(bySettingHour: 20, minute: 30, second: 0, of: now) ?? now,
                name: "南山周四混双局",
                venueName: shenzhenVenues[0].name,
                courtName: "09 号场",
                level: "Lv.3.0–4.0",
                skillMin: 3.0,
                skillMax: 4.0,
                capacity: 6,
                joinedCount: 5,
                hostName: "Suki",
                memberNames: ["Suki", "Kai", "Mo", "Yan", "Pei"],
                feeText: "AA",
                status: .almostFull
            )
        ]

        return [
            "shanghai-pudong": ArenaCityContent(
                sourceLabel: "预览服务",
                venues: pudongVenues,
                matches: pudongMatches,
                events: pudongEvents
            ),
            "shanghai-zhangjiang": ArenaCityContent(
                sourceLabel: "预览服务",
                venues: zhangjiangVenues,
                matches: zhangjiangMatches,
                events: [pudongEvents[1]]
            ),
            "shenzhen-nanshan": ArenaCityContent(
                sourceLabel: "预览服务",
                venues: shenzhenVenues,
                matches: shenzhenMatches,
                events: [pudongEvents[0]]
            )
        ]
    }()

    static func nearestCity(to coordinate: CLLocationCoordinate2D, within cities: [ArenaCity]) -> ArenaCity {
        let source = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return cities.min {
            let lhs = CLLocation(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
            let rhs = CLLocation(latitude: $1.coordinate.latitude, longitude: $1.coordinate.longitude)
            return lhs.distance(from: source) < rhs.distance(from: source)
        } ?? supportedCities.first ?? .fallback
    }

    static func region(for coordinates: [ArenaCoordinate], fallback: ArenaCoordinate) -> MKCoordinateRegion {
        guard !coordinates.isEmpty else {
            return MKCoordinateRegion(
                center: fallback.clCoordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.045, longitudeDelta: 0.045)
            )
        }

        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        let minLat = latitudes.min() ?? fallback.latitude
        let maxLat = latitudes.max() ?? fallback.latitude
        let minLon = longitudes.min() ?? fallback.longitude
        let maxLon = longitudes.max() ?? fallback.longitude

        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude: (minLat + maxLat) / 2,
                longitude: (minLon + maxLon) / 2
            ),
            span: MKCoordinateSpan(
                latitudeDelta: max(0.02, (maxLat - minLat) * 1.6),
                longitudeDelta: max(0.02, (maxLon - minLon) * 1.6)
            )
        )
    }
}
