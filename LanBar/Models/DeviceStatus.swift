// LanBar/Models/DeviceStatus.swift
import SwiftUI

struct DeviceStatus: Equatable {
    enum State: Equatable { case online, offline, unknown }

    var state: State = .unknown
    var latency: Double?

    var color: Color {
        switch state {
        case .online: return .green
        case .offline: return .secondary
        case .unknown: return .secondary
        }
    }

    var label: LocalizedStringKey {
        switch state {
        case .online: return "status.online"
        case .offline: return "status.offline"
        case .unknown: return "status.checking"
        }
    }
}
