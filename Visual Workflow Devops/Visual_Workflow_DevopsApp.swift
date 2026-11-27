//
//  Visual_Workflow_DevopsApp.swift
//  Visual Workflow Devops
//
//  Created by Alessandro on 27/11/2026.
//

import SwiftUI

@main
struct Visual_Workflow_DevopsApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 820, minHeight: 520)
        }
        .defaultSize(width: 1080, height: 680)

        Settings { AgentSettings() }
    }
}
