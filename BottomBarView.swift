//
//  File.swift
//  The Project
//
//  Created by Soren Widman on 12/4/25.
//

import Foundation
import SwiftUI

enum AppTab: String, CaseIterable {
    case people = "People"
    case messages = "Messages"
    case settings = "Settings"
    case help = "Help"
    
    var symbolImage: String{
        switch self {
        case .people:
            return "person.3.fill"
        case .messages:
            return "bubble.right.fill"
        case .settings:
            return "gearshape.fill"
        case .help:
            return "questionmarkcircle.fill"
        }
    }
}



struct BottombarView: View {
    @Binding var selection: PresentationDetent
    @State private var activeTab: AppTab = .people
    var body: some View{
        ListView()
    }
}
