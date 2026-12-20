import Foundation

#if canImport(Darwin) && canImport(IOKit)
import IOKit

public final class ThermalSensorReader {
    private typealias ClientCreate = @convention(c) (CFAllocator?) -> OpaquePointer?
    private typealias ClientSetMatching = @convention(c) (OpaquePointer?, CFDictionary) -> Int32
    private typealias ClientCopyServices = @convention(c) (OpaquePointer?) -> OpaquePointer?
    private typealias ServiceCopyProperty = @convention(c) (OpaquePointer?, CFString) -> OpaquePointer?
    private typealias ServiceCopyEvent = @convention(c) (OpaquePointer?, Int64, Int32, Int64) -> OpaquePointer?
    private typealias EventGetFloatValue = @convention(c) (OpaquePointer?, Int32) -> Double

    private struct Symbols {
        let clientCreate: ClientCreate
        let clientSetMatching: ClientSetMatching
        let clientCopyServices: ClientCopyServices
        let serviceCopyProperty: ServiceCopyProperty
        let serviceCopyEvent: ServiceCopyEvent
        let eventGetFloatValue: EventGetFloatValue
    }

    private static let temperatureEventType: Int64 = 15
    private static let temperatureField: Int32 = 15 << 16
    private static let maximumTemperature: Double = 150
    private static let temperatureUsagePage = 0xFF00
    private static let temperatureUsage = 5
    private static let tdieMarker = "tdie"

    private let symbols: Symbols?
    private let client: CFTypeRef?
    private let services: CFArray?
    private let dieSensors: [OpaquePointer]

    public init() {
        guard let resolved = Self.resolveSymbols(),
              let clientPointer = resolved.clientCreate(nil)
        else {
            symbols = nil
            client = nil
            services = nil
            dieSensors = []
            return
        }
        symbols = resolved
        client = Unmanaged<CFTypeRef>
            .fromOpaque(UnsafeRawPointer(clientPointer))
            .takeRetainedValue()

        let matching: [String: Any] = [
            "PrimaryUsagePage": Self.temperatureUsagePage,
            "PrimaryUsage": Self.temperatureUsage,
        ]
        _ = resolved.clientSetMatching(clientPointer, matching as CFDictionary)

        guard let servicesPointer = resolved.clientCopyServices(clientPointer) else {
            services = nil
            dieSensors = []
            return
        }
        let copiedServices = Unmanaged<CFArray>
            .fromOpaque(UnsafeRawPointer(servicesPointer))
            .takeRetainedValue()
        services = copiedServices
        dieSensors = Self.dieSensorHandles(
            in: copiedServices,
            copyProperty: resolved.serviceCopyProperty
        )
    }

    public func hottestDieTemperature() -> Double? {
        guard let symbols, !dieSensors.isEmpty else {
            return nil
        }

        var hottest: Double = 0
        for sensor in dieSensors {
            guard let event = symbols.serviceCopyEvent(sensor, Self.temperatureEventType, 0, 0) else {
                continue
            }
            let value = symbols.eventGetFloatValue(event, Self.temperatureField)
            Unmanaged<CFTypeRef>.fromOpaque(UnsafeRawPointer(event)).release()
            if value <= 0 || value >= Self.maximumTemperature {
                continue
            }
            if value > hottest {
                hottest = value
            }
        }

        guard hottest > 0 else {
            return nil
        }
        return hottest
    }

    private static func resolveSymbols() -> Symbols? {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW),
              let createSymbol = dlsym(handle, "IOHIDEventSystemClientCreate"),
              let setMatchingSymbol = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
              let copyServicesSymbol = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
              let copyPropertySymbol = dlsym(handle, "IOHIDServiceClientCopyProperty"),
              let copyEventSymbol = dlsym(handle, "IOHIDServiceClientCopyEvent"),
              let floatSymbol = dlsym(handle, "IOHIDEventGetFloatValue")
        else {
            return nil
        }

        return Symbols(
            clientCreate: unsafeBitCast(createSymbol, to: ClientCreate.self),
            clientSetMatching: unsafeBitCast(setMatchingSymbol, to: ClientSetMatching.self),
            clientCopyServices: unsafeBitCast(copyServicesSymbol, to: ClientCopyServices.self),
            serviceCopyProperty: unsafeBitCast(copyPropertySymbol, to: ServiceCopyProperty.self),
            serviceCopyEvent: unsafeBitCast(copyEventSymbol, to: ServiceCopyEvent.self),
            eventGetFloatValue: unsafeBitCast(floatSymbol, to: EventGetFloatValue.self)
        )
    }

    private static func dieSensorHandles(
        in services: CFArray,
        copyProperty: ServiceCopyProperty
    ) -> [OpaquePointer] {
        var handles: [OpaquePointer] = []
        let count = CFArrayGetCount(services)
        for index in 0..<count {
            guard let rawService = CFArrayGetValueAtIndex(services, index) else {
                continue
            }
            let service = OpaquePointer(rawService)
            guard let productPointer = copyProperty(service, "Product" as CFString) else {
                continue
            }
            let product = Unmanaged<CFTypeRef>
                .fromOpaque(UnsafeRawPointer(productPointer))
                .takeRetainedValue()
            guard let name = product as? String, name.lowercased().contains(tdieMarker) else {
                continue
            }
            handles.append(service)
        }
        return handles
    }
}
#endif
