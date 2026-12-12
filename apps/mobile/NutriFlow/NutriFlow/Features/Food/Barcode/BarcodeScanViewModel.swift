import Foundation
import Observation
import Vision

@MainActor
@Observable
final class BarcodeScanViewModel {

    enum State: Equatable {
        case preparing
        case scanning
        case lookingUp(barcode: String)
        case invalidBarcode
        case notFound(barcode: String)
        case permissionDenied
        case failed(AppError)
    }

    private(set) var state: State = .preparing
    private(set) var foundFood: CatalogFood?

    let scanner: any BarcodeScanning

    private let service: FoodServiceProtocol
    @ObservationIgnored private let analyticsTracker: AnalyticsTracking?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    private var isBusy = false

    init(
        scanner: any BarcodeScanning = BarcodeScannerService(),
        service: FoodServiceProtocol,
        analyticsTracker: AnalyticsTracking? = nil
    ) {
        self.scanner = scanner
        self.service = service
        self.analyticsTracker = analyticsTracker
    }

    func trackScreenView() {
        analyticsTracker?.track(.screenView(screen: "barcode_scan"))
    }

    func beginScanning() {
        guard !isBusy else { return }
        scanTask?.cancel()
        scanTask = Task { await start() }
    }

    private func start() async {
        guard !isBusy, foundFood == nil else { return }

        isBusy = true
        defer {
            isBusy = false
            scanner.stop()
        }

        if scanner.state != .ready {
            state = .preparing
            await scanner.prepare()
        }

        switch scanner.state {
        case .denied:
            state = .permissionDenied
            return

        case .failed, .idle, .requestingPermission:
            state = .failed(.unknown)
            return

        case .ready:
            break
        }

        state = .scanning

        do {
            let barcode = try await scanner.scanOnce()
            await lookup(barcode)

        } catch BarcodeScannerError.cancelled {
            // Screen was dismissed while waiting for a code.

        } catch {
            let mapped = ErrorMapper.map(error)
            if mapped != .cancelled {
                state = .failed(mapped)
            }
        }
    }

    func scanAgain() {
        guard !isBusy else { return }
        foundFood = nil
        beginScanning()
    }

    func stop() {
        scanTask?.cancel()
        scanTask = nil
        scanner.stop()
    }

    func toggleTorch() {
        scanner.toggleTorch()
    }

    func scan(imageData: Data) async {
        scanTask?.cancel()
        scanTask = nil
        scanner.stop()
        foundFood = nil

        do {
            guard let barcode = try await Self.detectBarcode(in: imageData) else {
                state = .invalidBarcode
                return
            }
            await lookup(barcode)
        } catch {
            let mapped = ErrorMapper.map(error)
            if mapped != .cancelled {
                state = .failed(mapped)
            }
        }
    }

    func photoImportFailed() {
        state = .failed(.unknown)
    }

    private func lookup(_ barcode: String) async {
        state = .lookingUp(barcode: barcode)

        do {
            foundFood = try await service.getFoodByBarcode(barcode)

        } catch {
            if let apiError = error as? APIError {
                switch apiError.statusCode {
                case 400:
                    // Invalid GTIN / non-numeric / wrong length.
                    state = .invalidBarcode
                    return

                case 404:
                    // Valid GTIN, product is not in our catalog or OFF.
                    analyticsTracker?.track(.barcodeNotFound(barcode: barcode))
                    state = .notFound(barcode: barcode)
                    return

                default:
                    break
                }
            }

            let mapped = ErrorMapper.map(error)
            guard mapped != .cancelled else { return }

            // 503 service-unavailable, 429 rate-limited, offline, timeout.
            state = .failed(mapped)
        }
    }

    private static func detectBarcode(in imageData: Data) async throws -> String? {
        try await Task.detached(priority: .userInitiated) {
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.ean13, .ean8, .upce, .code128]

            let handler = VNImageRequestHandler(data: imageData, options: [:])
            try handler.perform([request])

            return request.results?
                .compactMap(\.payloadStringValue)
                .first(where: { !$0.isEmpty })
        }.value
    }
}
