//
//  ScanFoodView.swift
//  Nutriflow
//
//  Created by Artem on 28.08.2026.
//

import SwiftUI
import UIKit
import PhotosUI

struct ScanFoodView: View {
    
    let onFinished: ([ScanAnalysisItem], Data?) -> Void
    
    @State
    private var viewModel: ScanFoodViewModel
    @State private var selectedPhoto: PhotosPickerItem?
    
    private let analyticsTracker: AnalyticsTracking?
    
    @Environment(\.dismiss)
    private var dismiss
    
    init (service: FoodServiceProtocol, analyticsTracker: AnalyticsTracking? = nil, onFinished: @escaping ([ScanAnalysisItem], Data?)-> Void){
        self.onFinished = onFinished
        self.analyticsTracker = analyticsTracker
        _viewModel = State(
            initialValue: ScanFoodViewModel(
                camera: CameraService(),
                foodService: service,
                analyticsTracker: analyticsTracker
            )
        )
        
    }
    
    var body: some View {
        ZStack{
            AppColors.background
                .ignoresSafeArea()
            
            content
        }
        .navigationTitle("ScanFood")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar{
            ToolbarItem(placement: .cancellationAction){
                Button("Cancel"){
                    viewModel.stopCamera()
                    dismiss()
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                galleryPickerLabel
            }
        }
        .task {
            print("[Scan] view appear, preparing camera")
            viewModel.trackScreenView()
            await viewModel.prepareCamera()
        }
        .onDisappear{
            print("[Scan] view disappear, stopping camera")
            viewModel.stopCamera()
        }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }

            Task {
                defer { selectedPhoto = nil }
                do {
                    guard let imageData = try await item.loadTransferable(type: Data.self) else {
                        viewModel.photoImportFailed()
                        return
                    }
                    await viewModel.scan(imageData: imageData)
                } catch {
                    viewModel.photoImportFailed()
                }
            }
        }
    }
    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .preparing:
            ProgressView()
                .tint(AppColors.accent)
            
        case .ready:
            cameraContent
            
        case .capturing, .analyzing:
            loadingView(title: "Wait, analyzing...")
            
        case .completed:
            completedView
            
        case .notFound:
            notFoundView
            
        case .failed(let error):
            errorView(error)
        }
    }
    
    private var cameraContent: some View{
        ZStack{
            CameraPreview(session: viewModel.camera.session)
                .ignoresSafeArea()
            VStack {
                Spacer()

                HStack(spacing: 34) {
                    galleryButton
                    shutterButton
                }
            }
            .padding(.bottom, 30)
        }
    }
    
    private var shutterButton: some View {
        Button {
            Task { await viewModel.scan() }
        } label: {
            ZStack {
                Circle()
                    .fill(.white)
                    .frame(width: 76, height: 76)
                
                Circle()
                    .stroke(.white.opacity(0.5), lineWidth: 4)
                    .frame(width: 88, height: 88)
            }
        }
    }

    private var galleryButton: some View {
        galleryPickerLabel
            .labelStyle(.iconOnly)
            .frame(width: 76, height: 76)
            .background(.black.opacity(0.45), in: Circle())
            .overlay {
                Circle()
                    .stroke(.white.opacity(0.35), lineWidth: 1)
            }
    }

    private var galleryPickerLabel: some View {
        PhotosPicker(selection: $selectedPhoto, matching: .images) {
            Label("Photo Library", systemImage: "photo.on.rectangle.angled")
        }
        .accessibilityLabel("Choose food photo from gallery")
    }
    
    private func loadingView(title: String) -> some View {
        ZStack {
            AppColors.background
                .ignoresSafeArea()

            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                    .tint(AppColors.accent)

                Text(title)
                    .font(.headline)
                    .foregroundColor(AppColors.textPrimary)
            }
        }
    }
    
    private var completedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundColor(AppColors.accent)
            
            Text("Found \(viewModel.result.count) item(s)")
                .font(.headline)
                .foregroundColor(AppColors.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
            
            Button("View Result") {
                print("[Scan] user tapped View Result")
                onFinished(viewModel.result, viewModel.capturedImageData)
            }
            .buttonStyle(.borderedProminent)
            .tint(AppColors.accent)
        }
    }
    
    private var notFoundView: some View {
        VStack(spacing: 16){
            Image(systemName: "magnifyingglass")
                .font(.system(size: 42))
                .foregroundColor(AppColors.textSecondary)

            Text("No food recognized")
                .font(.headline)
                .foregroundColor(AppColors.textPrimary)

            Text("Try again with better lighting and food clearly visible.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundColor(AppColors.textSecondary)
                .padding(.horizontal, 30)

            Button("Take another photo"){
                Task {
                    viewModel.reset()
                    await viewModel.prepareCamera()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(AppColors.accent)
        }
    }

    private func errorView(_ error: AppError) -> some View {
        let presentation = ErrorPresentation(error: error)
        return VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 42))
                .foregroundColor(AppColors.accent)

            VStack(spacing: 4) {
                Text(presentation.title)
                    .font(.headline)
                    .foregroundColor(AppColors.textPrimary)
                Text(presentation.message)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundColor(AppColors.textSecondary)
            }
            .padding(.horizontal, 30)

            if presentation.allowsRetry {
                Button("Try again") {
                    Task { await viewModel.prepareCamera() }
                }
                .buttonStyle(.borderedProminent)
                .tint(AppColors.accent)
            }

            Button("Cancel"){
                dismiss()
            }
            .buttonStyle(.bordered)
            .foregroundColor(AppColors.textSecondary)
        }
    }
    
}
