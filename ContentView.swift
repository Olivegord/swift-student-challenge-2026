import SwiftUI
import MapKit

extension MKCoordinateRegion {
    static let ApplePark = MKCoordinateRegion(center: .init(latitude: 37.3, longitude: -122), latitudinalMeters: 1000, longitudinalMeters: 1000)
}




struct ContentView: View {
    
    @State private var showBottomSheet: Bool = true
    @State private var selection: PresentationDetent = .height(80)
    
    var body: some View {
        AutomataShaderView()
            .sheet(isPresented: $showBottomSheet) {
               BottombarView(selection: $selection)
                    .presentationDetents([.height(80), .fraction(0.74)], selection: $selection)
                    .presentationBackgroundInteraction(.enabled)
                    .interactiveDismissDisabled(true)
            }
        
    }
}

