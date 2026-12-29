import XCTest
@testable import Kwils

final class Phase3ContractTests: XCTestCase {
    func testSessionEventRoundTripsWithSessionTimelineTimestamp() throws {
        let event = SessionEvent(
            sessionId: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            eventId: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            timestamp: SessionTimelineTimestamp(microseconds: 12_345_678),
            type: .smashCandidate,
            source: .actionClassifier,
            confidence: 0.91,
            metadata: ["camera_source_id": "cam-01"]
        )

        let decoded: SessionEvent = try roundTrip(event)

        XCTAssertEqual(decoded, event)
        XCTAssertEqual(decoded.timestamp.seconds, 12.345678, accuracy: 0.000001)
    }

    func testAnalysisStatusesAndPartialResultRoundTrip() throws {
        XCTAssertEqual(try roundTrip(AnalysisStatus.allCases), AnalysisStatus.allCases)

        let sessionId = UUID()
        let analysis = SessionAnalysis(
            sessionId: sessionId,
            analysisVersion: "3.0",
            modelVersions: ["pose": "1.2.0"],
            status: .partial,
            startedAt: Date(timeIntervalSince1970: 100),
            completedAt: nil,
            summary: SessionAnalysisSummary(rallyCount: 12, highlightCount: 2, scoreline: nil, notes: ["shuttle model unavailable"]),
            events: [
                SessionEvent(
                    sessionId: sessionId,
                    timestamp: SessionTimelineTimestamp(seconds: 4.25),
                    type: .playerDetected,
                    source: .poseProvider,
                    confidence: 0.88
                )
            ],
            highlights: [],
            playerMetrics: [],
            quality: AnalysisQuality(
                analyzedDuration: SessionTimelineTimestamp(seconds: 90),
                coverage: 0.72,
                calibrationConfidence: nil,
                warnings: ["partial analysis"]
            )
        )

        XCTAssertEqual(try roundTrip(analysis), analysis)
        XCTAssertEqual(analysis.status, .partial)
    }

    func testProcessingJobStatusesRoundTripAndProgressIsBounded() throws {
        XCTAssertEqual(try roundTrip(ProcessingJobStatus.allCases), ProcessingJobStatus.allCases)

        let job = ProcessingJob(
            type: .hlsProcessing,
            resourceId: "asset-123",
            status: .running,
            progress: 1.4,
            createdAt: Date(timeIntervalSince1970: 200),
            startedAt: Date(timeIntervalSince1970: 201)
        )

        XCTAssertEqual(job.progress, 1)
        XCTAssertEqual(try roundTrip(job), job)
    }

    func testCaptureContextAndRouteRoundTrip() throws {
        let context = CaptureContext(
            sessionIntent: .match,
            sportType: .badminton,
            venueId: UUID(),
            courtId: UUID(),
            matchId: UUID(),
            bookingId: nil,
            requestedCameraMode: .match,
            source: .arena
        )
        let route = AppRoute.record(context: context)

        XCTAssertEqual(try roundTrip(context), context)
        XCTAssertEqual(try roundTrip(route), route)
        XCTAssertEqual(route.captureContext, context)
    }

    func testFeatureFlagsAreIndependentlyDisabledByReleaseDefault() throws {
        for flag in FeatureFlag.allCases {
            XCTAssertFalse(FeatureFlagConfiguration.releaseDefault.isEnabled(flag))
        }

        let configuration = FeatureFlagConfiguration(enabled: [.poseOverlay, .autoHighlight, .poseOverlay])
        XCTAssertTrue(configuration.isEnabled(.poseOverlay))
        XCTAssertTrue(configuration.isEnabled(.autoHighlight))
        XCTAssertFalse(configuration.isEnabled(.remoteCamera))
        XCTAssertEqual(try roundTrip(configuration), configuration)
    }

    func testAIServiceStateRoundTripPreservesFailureReason() throws {
        let state = AIServiceState.failed("model_unavailable")
        XCTAssertEqual(try roundTrip(state), state)
    }

    func testVenueKwilsSupportComesOnlyFromCaptureCapability() {
        let venueID = UUID()
        let unsupported = makeVenue(id: venueID, name: "Kwils 字样普通场馆", capability: nil)
        let supportedID = UUID()
        let supported = makeVenue(
            id: supportedID,
            name: "普通命名场馆",
            capability: capability(
                venueID: supportedID,
                courtID: ArenaVenue.previewCourtID(venueID: supportedID, index: 0)
            )
        )

        XCTAssertFalse(unsupported.kwilsSupported)
        XCTAssertTrue(supported.kwilsSupported)
    }

    func testCaptureReservationRejectsConcurrentCourtOverlap() async throws {
        let repository = ArenaCapturePreviewRepository()
        let venueID = UUID()
        let courtID = UUID()
        let capability = capability(venueID: venueID, courtID: courtID)
        let startAt = Date().addingTimeInterval(600)
        let endAt = startAt.addingTimeInterval(3_600)

        let outcomes = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
            for _ in 0..<2 {
                group.addTask {
                    do {
                        _ = try await repository.createReservation(
                            userId: UUID(),
                            venueId: venueID,
                            courtId: courtID,
                            matchId: nil,
                            startAt: startAt,
                            endAt: endAt,
                            capability: capability
                        )
                        return true
                    } catch ArenaCaptureRepositoryError.reservationConflict {
                        return false
                    } catch {
                        return false
                    }
                }
            }
            var values: [Bool] = []
            for await value in group { values.append(value) }
            return values
        }

        XCTAssertEqual(outcomes.filter { $0 }.count, 1)
        XCTAssertEqual(outcomes.filter { !$0 }.count, 1)
    }

    @MainActor
    func testCaptureAccessRequiresReservationAndRejectsExpiredToken() async throws {
        let missingFlow = ArenaCaptureFlowModel(currentUser: .currentPreview, venueCaptureEnabled: true)
        let missingContext = CaptureContext(
            sessionIntent: .venueSession,
            sportType: .badminton,
            venueId: UUID(),
            courtId: UUID(),
            matchId: nil,
            bookingId: UUID(),
            requestedCameraMode: .record,
            devicePreference: .venueCamera,
            source: .arena
        )
        do {
            _ = try await missingFlow.validateForRecord(context: missingContext, token: nil)
            XCTFail("Expected reservationMissing.")
        } catch let error as CaptureAccessError {
            XCTAssertEqual(error, .reservationMissing)
        }

        let expiredRepository = ArenaCapturePreviewRepository(
            now: { Date(timeIntervalSince1970: 100) },
            tokenLifetime: -1
        )
        let expiredFlow = ArenaCaptureFlowModel(
            repository: expiredRepository,
            currentUser: .currentPreview,
            venueCaptureEnabled: true
        )
        let venue = makeSupportedVenue()
        await expiredFlow.createPreviewBooking(venue: venue, courtID: venue.resolvedCourts[0].id)
        await expiredFlow.checkIn()

        let expiredRoute = await expiredFlow.prepareVenueCaptureRoute()
        XCTAssertNil(expiredRoute)
        XCTAssertEqual(expiredFlow.lastError, .tokenExpired)
    }

    @MainActor
    func testEdgeOfflineMaintenanceAndPhoneFallback() async throws {
        let network = VenueCaptureNetworkSimulator()
        let flow = ArenaCaptureFlowModel(networkSimulator: network, currentUser: .currentPreview, venueCaptureEnabled: true)
        let venue = makeSupportedVenue()
        await flow.createPreviewBooking(venue: venue, courtID: venue.resolvedCourts[0].id)
        await flow.checkIn()

        await flow.setEdgeState(.offline)
        let offlineRoute = await flow.prepareVenueCaptureRoute()
        XCTAssertNil(offlineRoute)
        XCTAssertEqual(flow.lastError, .deviceOffline)

        await flow.setEdgeState(.maintenance)
        let maintenanceRoute = await flow.prepareVenueCaptureRoute()
        XCTAssertNil(maintenanceRoute)
        XCTAssertEqual(flow.lastError, .deviceMaintenance)

        let fallbackRoute = try XCTUnwrap(flow.preparePhoneFallbackRoute())
        let fallback = try XCTUnwrap(fallbackRoute.captureContext)
        XCTAssertEqual(fallback.devicePreference, .phone)
        XCTAssertEqual(fallback.venueId, venue.id)
        XCTAssertEqual(fallback.courtId, venue.resolvedCourts[0].id)
        XCTAssertEqual(fallback.captureReservationId, flow.currentReservation?.id)
        let fallbackValidation = try await flow.validateForRecord(context: fallback, token: nil)
        XCTAssertEqual(fallbackValidation, .phone)
    }

    func testCompletedSessionIsOwnerOnlyUntilExplicitGrant() async throws {
        let repository = ArenaCapturePreviewRepository()
        let ownerID = UUID()
        let viewerID = UUID()
        let venueID = UUID()
        let courtID = UUID()
        let matchID = UUID()
        let created = try await repository.createReservation(
            userId: ownerID,
            venueId: venueID,
            courtId: courtID,
            matchId: matchID,
            startAt: Date(),
            endAt: Date().addingTimeInterval(3_600),
            capability: capability(venueID: venueID, courtID: courtID)
        )
        let venueCapability = capability(venueID: venueID, courtID: courtID)
        _ = try await repository.prepareReservation(
            reservationId: created.1.id,
            userId: ownerID,
            capability: venueCapability
        )
        let payload = try await repository.issueCheckInPayload(reservationId: created.1.id, userId: ownerID)
        _ = try await repository.checkIn(payload: payload, userId: ownerID)
        let session = CaptureSessionReference(
            recordingSessionId: UUID(),
            recordingId: UUID(),
            context: CaptureContext(
                sessionIntent: .match,
                sportType: .badminton,
                venueId: venueID,
                courtId: courtID,
                matchId: matchID,
                bookingId: created.0.id,
                captureReservationId: created.1.id,
                requestedCameraMode: .match,
                devicePreference: .phone,
                source: .arena
            )
        )
        _ = try await repository.markActive(
            reservationId: created.1.id,
            userId: ownerID,
            sessionId: session.recordingSessionId
        )
        _ = try await repository.complete(
            reservationId: created.1.id,
            userId: ownerID,
            session: session
        )

        let ownerSessions = await repository.sessionReferences(matchId: matchID, userId: ownerID)
        let viewerSessionsBeforeGrant = await repository.sessionReferences(matchId: matchID, userId: viewerID)
        XCTAssertEqual(ownerSessions, [session])
        XCTAssertTrue(viewerSessionsBeforeGrant.isEmpty)

        try await repository.grantSessionAccess(
            session: session,
            to: viewerID,
            role: .viewer,
            grantedBy: ownerID
        )
        let viewerSessionsAfterGrant = await repository.sessionReferences(matchId: matchID, userId: viewerID)
        XCTAssertEqual(viewerSessionsAfterGrant, [session])
    }

    func testRecordingManifestPersistsArenaContextWithoutAccessToken() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("arena-phase3-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        let matchID = UUID()
        let bookingID = UUID()
        let reservationID = UUID()

        let session = try await manager.createSession(
            primaryCameraId: "phone-camera",
            cameraIds: ["phone-camera"],
            venueId: UUID().uuidString,
            courtId: UUID().uuidString,
            matchId: matchID.uuidString,
            bookingId: bookingID.uuidString,
            captureReservationId: reservationID.uuidString,
            captureSource: CaptureContextSource.arena.rawValue
        )

        XCTAssertEqual(session.matchId, matchID.uuidString)
        XCTAssertEqual(session.bookingId, bookingID.uuidString)
        XCTAssertEqual(session.captureReservationId, reservationID.uuidString)
        XCTAssertEqual(session.captureSource, CaptureContextSource.arena.rawValue)
    }

    func testUpcomingCaptureContextIsRepositoryContractForToday() async throws {
        let repository = ArenaCapturePreviewRepository()
        let userID = UUID()
        let venueID = UUID()
        let courtID = UUID()
        let created = try await repository.createReservation(
            userId: userID,
            venueId: venueID,
            courtId: courtID,
            matchId: nil,
            startAt: Date().addingTimeInterval(900),
            endAt: Date().addingTimeInterval(4_500),
            capability: capability(venueID: venueID, courtID: courtID)
        )

        let upcoming = await repository.upcomingCaptureContexts(userId: userID)
        XCTAssertEqual(upcoming.map(\.captureReservationId), [created.1.id])
        XCTAssertTrue(upcoming[0].venueSupportsCapture)
    }

    func testPhase4AvailabilityUsesCapabilityHealthReservationAndTimeRange() async throws {
        let network = VenueCaptureNetworkSimulator()
        let repository = ArenaCapturePreviewRepository(network: network)
        let venueID = UUID()
        let courtID = UUID()
        let venueCapability = capability(venueID: venueID, courtID: courtID)
        let range = ArenaCaptureTimeRange(
            startAt: Date().addingTimeInterval(600),
            endAt: Date().addingTimeInterval(4_200)
        )

        let available = await repository.captureAvailability(
            venueId: venueID,
            courtId: courtID,
            timeRange: range,
            capability: venueCapability,
            excludingReservationId: nil
        )
        XCTAssertEqual(available.status, .available)
        XCTAssertEqual(CaptureReadiness.evaluate(availability: available, reservation: nil).status, .bookable)

        _ = try await repository.createReservation(
            userId: UUID(),
            venueId: venueID,
            courtId: courtID,
            matchId: nil,
            startAt: range.startAt,
            endAt: range.endAt,
            capability: venueCapability
        )
        let reserved = await repository.captureAvailability(
            venueId: venueID,
            courtId: courtID,
            timeRange: range,
            capability: venueCapability,
            excludingReservationId: nil
        )
        XCTAssertEqual(reserved.status, .reserved)

        await network.setState(.maintenance)
        let maintenance = await repository.captureAvailability(
            venueId: venueID,
            courtId: courtID,
            timeRange: range,
            capability: venueCapability,
            excludingReservationId: nil
        )
        XCTAssertEqual(maintenance.status, .maintenance)

        await network.setState(.offline)
        let offline = await repository.captureAvailability(
            venueId: venueID,
            courtId: courtID,
            timeRange: range,
            capability: venueCapability,
            excludingReservationId: nil
        )
        XCTAssertEqual(offline.status, .offline)

        let unsupported = await repository.captureAvailability(
            venueId: venueID,
            courtId: UUID(),
            timeRange: range,
            capability: venueCapability,
            excludingReservationId: nil
        )
        XCTAssertEqual(unsupported.status, .unsupported)
    }

    func testPhase4CheckInPayloadIsShortLivedAndOneTime() async throws {
        let repository = ArenaCapturePreviewRepository()
        let userID = UUID()
        let venueID = UUID()
        let courtID = UUID()
        let venueCapability = capability(venueID: venueID, courtID: courtID)
        let created = try await repository.createReservation(
            userId: userID,
            venueId: venueID,
            courtId: courtID,
            matchId: nil,
            startAt: Date().addingTimeInterval(600),
            endAt: Date().addingTimeInterval(4_200),
            capability: venueCapability
        )
        let ready = try await repository.prepareReservation(
            reservationId: created.1.id,
            userId: userID,
            capability: venueCapability
        )
        XCTAssertEqual(ready.status, .ready)

        let payload = try await repository.issueCheckInPayload(reservationId: ready.id, userId: userID)
        XCTAssertEqual(payload.reservationId, ready.id)
        XCTAssertLessThan(Date(), payload.validUntil)
        let checkedIn = try await repository.checkIn(payload: payload, userId: userID)
        XCTAssertEqual(checkedIn.status, .checkedIn)

        do {
            _ = try await repository.checkIn(payload: payload, userId: userID)
            XCTFail("Expected a consumed Check-In payload to be rejected.")
        } catch ArenaCaptureRepositoryError.checkInAlreadyUsed {
        }
    }

    func testPhase4AccessGrantIsBoundToContextAndDevice() async throws {
        let repository = ArenaCapturePreviewRepository()
        let userID = UUID()
        let venueID = UUID()
        let courtID = UUID()
        let venueCapability = capability(venueID: venueID, courtID: courtID)
        let created = try await repository.createReservation(
            userId: userID,
            venueId: venueID,
            courtId: courtID,
            matchId: nil,
            startAt: Date().addingTimeInterval(600),
            endAt: Date().addingTimeInterval(4_200),
            capability: venueCapability
        )
        _ = try await repository.prepareReservation(
            reservationId: created.1.id,
            userId: userID,
            capability: venueCapability
        )
        let payload = try await repository.issueCheckInPayload(reservationId: created.1.id, userId: userID)
        _ = try await repository.checkIn(payload: payload, userId: userID)
        let grant = try await repository.issueAccessGrant(reservationId: created.1.id, userId: userID)
        let context = CaptureContext(
            sessionIntent: .venueSession,
            sportType: .badminton,
            venueId: venueID,
            courtId: courtID,
            matchId: nil,
            bookingId: created.0.id,
            captureReservationId: created.1.id,
            captureAccessReference: grant.reference,
            requestedCameraMode: .record,
            devicePreference: .venueCamera,
            source: .arena
        )

        XCTAssertFalse(grant.deviceId.isEmpty)
        XCTAssertEqual(grant.reference.reservationId, created.1.id)
        let validation = try await repository.validateAccessGrant(
            grant,
            context: context,
            userId: userID,
            forNewControlSession: true
        )
        XCTAssertEqual(validation, .venueCamera(cameraCount: 2))
    }

    func testPhase4DisconnectDuringCaptureKeepsSessionAndRejectsSilentCancel() async throws {
        let network = VenueCaptureNetworkSimulator(state: .disconnectDuringCapture)
        let repository = ArenaCapturePreviewRepository(network: network)
        let userID = UUID()
        let venueID = UUID()
        let courtID = UUID()
        let venueCapability = capability(venueID: venueID, courtID: courtID)
        let created = try await repository.createReservation(
            userId: userID,
            venueId: venueID,
            courtId: courtID,
            matchId: nil,
            startAt: Date().addingTimeInterval(600),
            endAt: Date().addingTimeInterval(4_200),
            capability: venueCapability
        )
        _ = try await repository.prepareReservation(
            reservationId: created.1.id,
            userId: userID,
            capability: venueCapability
        )
        let payload = try await repository.issueCheckInPayload(reservationId: created.1.id, userId: userID)
        _ = try await repository.checkIn(payload: payload, userId: userID)
        let grant = try await repository.issueAccessGrant(reservationId: created.1.id, userId: userID)
        let context = CaptureContext(
            sessionIntent: .venueSession,
            sportType: .badminton,
            venueId: venueID,
            courtId: courtID,
            matchId: nil,
            bookingId: created.0.id,
            captureReservationId: created.1.id,
            captureAccessReference: grant.reference,
            requestedCameraMode: .record,
            devicePreference: .venueCamera,
            source: .arena
        )
        _ = try await repository.validateAccessGrant(
            grant,
            context: context,
            userId: userID,
            forNewControlSession: true
        )
        let recordingSessionID = UUID()
        let capturing = try await repository.markActive(
            reservationId: created.1.id,
            userId: userID,
            sessionId: recordingSessionID
        )
        XCTAssertEqual(capturing.status, .capturing)
        let networkState = await network.currentState()
        XCTAssertEqual(networkState, .offline)

        do {
            _ = try await repository.cancel(reservationId: created.1.id, userId: userID)
            XCTFail("Capturing reservation must not be silently cancelled.")
        } catch ArenaCaptureRepositoryError.captureInProgress {
        }

        let session = CaptureSessionReference(
            recordingSessionId: recordingSessionID,
            recordingId: UUID(),
            context: context
        )
        let completed = try await repository.complete(
            reservationId: created.1.id,
            userId: userID,
            session: session
        )
        XCTAssertEqual(completed.status, .completed)
        XCTAssertEqual(completed.recordingSessionId, recordingSessionID)
    }

    func testPhase4MaintenanceBlocksCaptureReservation() async throws {
        let network = VenueCaptureNetworkSimulator(state: .maintenance)
        let repository = ArenaCapturePreviewRepository(network: network)
        let venueID = UUID()
        let courtID = UUID()
        do {
            _ = try await repository.createReservation(
                userId: UUID(),
                venueId: venueID,
                courtId: courtID,
                matchId: nil,
                startAt: Date().addingTimeInterval(600),
                endAt: Date().addingTimeInterval(4_200),
                capability: capability(venueID: venueID, courtID: courtID)
            )
            XCTFail("Maintenance must block capture reservation.")
        } catch ArenaCaptureRepositoryError.capabilityUnavailable {
        }
    }

    @MainActor
    func testCaptureFlowRequiresSignedInUserAndClearsBookingOnAccountSwitch() async throws {
        let flow = ArenaCaptureFlowModel(currentUser: nil, venueCaptureEnabled: true)
        let venue = makeSupportedVenue()

        await flow.createPreviewBooking(venue: venue, courtID: venue.resolvedCourts[0].id)
        XCTAssertNil(flow.currentBooking)
        XCTAssertNil(flow.currentReservation)

        flow.updateCurrentUser(ArenaUser(id: UUID(), displayName: "账号甲"))
        await flow.createPreviewBooking(venue: venue, courtID: venue.resolvedCourts[0].id)
        XCTAssertNotNil(flow.currentBooking)
        XCTAssertNotNil(flow.currentReservation)

        flow.updateCurrentUser(ArenaUser(id: UUID(), displayName: "账号乙"))
        XCTAssertNil(flow.currentBooking)
        XCTAssertNil(flow.currentReservation)
        XCTAssertNil(flow.pendingAccessToken)

        flow.updateCurrentUser(nil)
        XCTAssertNil(flow.currentUser)
    }

    func testArenaDemoPolicyRequiresDebugAndExplicitSwitch() {
        XCTAssertFalse(
            ArenaDemoPolicy.isDemoDataEnabled(
                isDebugBuild: false,
                environment: [
                    ArenaDemoPolicy.previewEnvironmentKey: "1",
                    ArenaDemoPolicy.demoEnvironmentKey: "1"
                ]
            )
        )
        XCTAssertFalse(ArenaDemoPolicy.isDemoDataEnabled(isDebugBuild: true, environment: [:]))
        XCTAssertFalse(
            ArenaDemoPolicy.isDemoDataEnabled(
                isDebugBuild: true,
                environment: [ArenaDemoPolicy.demoEnvironmentKey: "0"]
            )
        )
        XCTAssertTrue(
            ArenaDemoPolicy.isDemoDataEnabled(
                isDebugBuild: true,
                environment: [ArenaDemoPolicy.demoEnvironmentKey: "1"]
            )
        )
        XCTAssertTrue(
            ArenaDemoPolicy.isDemoDataEnabled(
                isDebugBuild: true,
                environment: [ArenaDemoPolicy.previewEnvironmentKey: "1"]
            )
        )
    }

    func testArenaDemoPolicyBlocksCaptureWithoutRealBackendUnlessDemo() {
        XCTAssertFalse(ArenaDemoPolicy.hasRealBackend)
        XCTAssertFalse(
            ArenaDemoPolicy.isCaptureFlowAllowed(
                venueCaptureFlagEnabled: true,
                hasRealBackend: false,
                isDemoDataEnabled: false
            )
        )
        XCTAssertFalse(
            ArenaDemoPolicy.isCaptureFlowAllowed(
                venueCaptureFlagEnabled: false,
                hasRealBackend: false,
                isDemoDataEnabled: true
            )
        )
        XCTAssertTrue(
            ArenaDemoPolicy.isCaptureFlowAllowed(
                venueCaptureFlagEnabled: true,
                hasRealBackend: false,
                isDemoDataEnabled: true
            )
        )
        XCTAssertTrue(
            ArenaDemoPolicy.isCaptureFlowAllowed(
                venueCaptureFlagEnabled: true,
                hasRealBackend: true,
                isDemoDataEnabled: false
            )
        )
        XCTAssertFalse(
            ArenaDemoPolicy.isCaptureFlowAllowed(
                venueCaptureFlagEnabled: false,
                hasRealBackend: true,
                isDemoDataEnabled: false
            )
        )
    }

    @MainActor
    func testArenaViewModelDefaultsToHonestEmptyStateWhenDemoDisabled() async {
        let model = ArenaViewModel(demoDataEnabled: false)
        XCTAssertTrue(model.showsComingSoonState)
        XCTAssertEqual(model.sourceLabel, "即将开放")

        await model.loadIfNeeded()
        XCTAssertTrue(model.venues.isEmpty)
        XCTAssertTrue(model.matches.isEmpty)
        XCTAssertTrue(model.events.isEmpty)
        XCTAssertTrue(model.filteredVenues.isEmpty)
        XCTAssertTrue(model.filteredMatches.isEmpty)
        XCTAssertTrue(model.filteredEvents.isEmpty)
        XCTAssertEqual(model.sourceLabel, "即将开放")
    }

    @MainActor
    func testArenaViewModelExplicitDemoModeLoadsPreviewData() async {
        let model = ArenaViewModel(demoDataEnabled: true)
        XCTAssertFalse(model.showsComingSoonState)

        await model.loadIfNeeded()
        XCTAssertFalse(model.venues.isEmpty)
        XCTAssertFalse(model.matches.isEmpty)
        XCTAssertFalse(model.events.isEmpty)
    }

    func testArenaUnavailableRepositoryRejectsMutationsHonestly() async {
        let repository = ArenaUnavailableRepository()
        let content = await repository.content(for: "shanghai-pudong")
        XCTAssertEqual(content.sourceLabel, "即将开放")
        XCTAssertTrue(content.venues.isEmpty)
        XCTAssertTrue(content.matches.isEmpty)
        XCTAssertTrue(content.events.isEmpty)

        let query = ArenaVenueQuery(
            latitude: 31.23,
            longitude: 121.54,
            radiusMeters: 5_000,
            filters: VenueFilter(),
            text: "",
            city: "上海市 浦东新区"
        )
        let venues = await repository.nearbyVenues(query)
        XCTAssertTrue(venues.isEmpty)

        do {
            _ = try await repository.joinMatch(matchID: UUID(), user: .currentPreview)
            XCTFail("Expected serviceUnavailable when joining without real backend.")
        } catch let error as ArenaJoinError {
            XCTAssertEqual(error, .serviceUnavailable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await repository.leaveMatch(matchID: UUID(), user: .currentPreview)
            XCTFail("Expected serviceUnavailable when leaving without real backend.")
        } catch let error as ArenaJoinError {
            XCTAssertEqual(error, .serviceUnavailable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testArenaCaptureFlowBlocksBookingCheckInAndRouteWhenDisabled() async throws {
        let flow = ArenaCaptureFlowModel(
            currentUser: .currentPreview,
            featureFlags: FeatureFlagConfiguration(enabled: [.venueCapture]),
            hasRealBackend: false,
            demoDataEnabled: false
        )
        XCTAssertFalse(flow.isCaptureFlowEnabled)
        let venue = makeSupportedVenue()

        await flow.createPreviewBooking(venue: venue, courtID: venue.resolvedCourts[0].id)
        XCTAssertNil(flow.currentBooking)
        XCTAssertNil(flow.currentReservation)
        XCTAssertTrue(flow.notice?.contains("即将开放") == true)

        await flow.checkIn()
        XCTAssertEqual(flow.lastError, .reservationNotReady)
        XCTAssertTrue(flow.notice?.contains("尚未开放") == true)

        let route = await flow.prepareVenueCaptureRoute()
        XCTAssertNil(route)
        XCTAssertEqual(flow.lastError, .reservationNotReady)
        XCTAssertTrue(flow.notice?.contains("尚未开放") == true)

        let venueContext = CaptureContext(
            sessionIntent: .venueSession,
            sportType: .badminton,
            venueId: venue.id,
            courtId: venue.resolvedCourts[0].id,
            matchId: nil,
            bookingId: nil,
            requestedCameraMode: .record,
            devicePreference: .venueCamera,
            source: .arena
        )
        do {
            _ = try await flow.validateForRecord(context: venueContext, token: nil)
            XCTFail("Expected reservationNotReady when venue capture backend is unavailable.")
        } catch let error as CaptureAccessError {
            XCTAssertEqual(error, .reservationNotReady)
        }

        let phoneContext = CaptureContext(
            sessionIntent: .freeRecording,
            sportType: .badminton,
            venueId: nil,
            courtId: nil,
            matchId: nil,
            bookingId: nil,
            requestedCameraMode: .record,
            devicePreference: .phone,
            source: .arena
        )
        let phoneValidation = try await flow.validateForRecord(context: phoneContext, token: nil)
        XCTAssertEqual(phoneValidation, .phone)
    }

    private func capability(venueID: UUID, courtID: UUID) -> VenueCaptureCapability {
        VenueCaptureCapability(
            venueId: venueID,
            supported: true,
            supportedCourtIds: [courtID],
            captureMode: .venueManaged,
            cameraCount: 2,
            availability: .available,
            requiresBooking: true,
            supportsMultiCamera: true,
            supportsLivePreview: true
        )
    }

    private func makeSupportedVenue() -> ArenaVenue {
        let id = UUID()
        return makeVenue(
            id: id,
            name: "Phase 3 Venue",
            capability: capability(
                venueID: id,
                courtID: ArenaVenue.previewCourtID(venueID: id, index: 0)
            )
        )
    }

    private func makeVenue(
        id: UUID,
        name: String,
        capability: VenueCaptureCapability?
    ) -> ArenaVenue {
        ArenaVenue(
            id: id,
            cityID: "test-city",
            imageName: "arena_venue_01",
            name: name,
            addressLine: "测试路 1 号",
            coordinate: .fallback,
            distanceMeters: 100,
            rating: 4.8,
            pricePerHour: 80,
            hoursText: "08:00-22:00",
            isOpenNow: true,
            facilities: [.airConditioning],
            skillBands: [.intermediate],
            bookingState: .connected,
            captureCapability: capability
        )
    }

    private func roundTrip<Value: Codable & Equatable>(_ value: Value) throws -> Value {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(value)
        return try JSONDecoder().decode(Value.self, from: data)
    }
}
