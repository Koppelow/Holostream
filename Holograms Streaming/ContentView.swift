//
//  ContentView.swift
//  Holograms Streaming
//
//  Created by Fredrik Eliassen on 14/07/2025.
//

import SwiftUI
struct ContentView: View {
    @EnvironmentObject var viewModel: VideoStreamViewModel;
    @State private var selection = "Select ID";
    let options = ["Select ID", "0", "1"];
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if let frame = viewModel.currentFrame  {
                    Image(nsImage: frame)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .edgesIgnoringSafeArea(.all)
                } else {
                    Color.black
                        .edgesIgnoringSafeArea(.all)
                    ProgressView("Initializing camera...")
                        .foregroundColor(.white)
                }
                /// Connection status overlay
                VStack {
                    Spacer()
                    Text(viewModel.connectionStatus)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.7))
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .padding(.bottom, 30)
                    /// Dropdown
                    Picker("ID", selection: $selection) {
                                    ForEach(options, id: \.self) { option in
                                        Text(option)
                                    }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 100)
                    .onChange(of: selection) { oldValue, newValue in
                        if (newValue == options[0]) {
                            selection = oldValue;
                            return
                        }
                        /// if there already is signaling in place, there might be an already established connection:
                        if (oldValue != options[0]) {
                            if (newValue != oldValue) {
                                viewModel.resetStream();
                            }
                        }
                        viewModel.stream(user_id: newValue)
                    }
                }
            }
        }
        .onAppear {
            print("appeared")
        }
        .onDisappear {
            print("disappeared")
        }
    }
}
