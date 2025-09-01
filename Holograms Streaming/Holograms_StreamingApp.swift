//
//  Holograms_StreamingApp.swift
//  Holograms Streaming
//
//  Created by Fredrik Eliassen on 14/07/2025.
//

import SwiftUI

@main
struct Holograms_StreamingApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(VideoStreamViewModel()) // id defaults to 0 unless 1
        }
    }
}

