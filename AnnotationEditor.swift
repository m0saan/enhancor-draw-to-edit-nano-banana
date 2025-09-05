import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Models

struct APIRequest: Codable {
    let data: APIData
    
    struct APIData: Codable {
        let prompt: String
        let inputImage: [String]
        let numOfImages: Int
        let model: String
        let maskStrokes: [MaskStroke]
        let maskMode: Bool
    }
}

struct MaskStroke: Codable {
    let x: Double
    let y: Double
    let size: Double
}

struct APIResponse: Codable {
    let success: Bool
    let requestId: String?
    let result: APIResult?
}

struct APIResult: Codable {
    let status: String
    let output: String?
    let processingTime: Double?
}

enum DrawingTool: String, CaseIterable {
    case pen = "pen"
    case arrow = "arrow"
    case mask = "mask"
    case text = "text"
    
    var icon: String {
        switch self {
        case .pen: return "pencil"
        case .arrow: return "arrow.up.right"
        case .mask: return "paintbrush"
        case .text: return "textformat"
        }
    }
}

struct DrawingStroke: Identifiable {
    let id = UUID()
    let tool: DrawingTool
    let points: [CGPoint]
    let color: Color
    let thickness: Double
    let timestamp: Date
}

struct AnnotationLayer: Identifiable {
    let id = UUID()
    var strokes: [DrawingStroke] = []
    var isVisible: Bool = true
    var name: String
}

// MARK: - Drawing Engine

struct DrawingCanvas: View {
    @Binding var currentTool: DrawingTool
    @Binding var currentColor: Color
    @Binding var currentThickness: Double
    @Binding var strokes: [DrawingStroke]
    @Binding var isDrawing: Bool
    
    @State private var currentPath: [CGPoint] = []
    @State private var startPoint: CGPoint = .zero
    
    var body: some View {
        Canvas { context, size in
            // Draw all existing strokes
            for stroke in strokes {
                drawStroke(stroke, in: context, size: size)
            }
            
            // Draw current path being drawn
            if !currentPath.isEmpty {
                drawCurrentPath(in: context, size: size)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !isDrawing {
                        isDrawing = true
                        startPoint = value.location
                        currentPath = [value.location]
                    } else {
                        currentPath.append(value.location)
                    }
                }
                .onEnded { _ in
                    if !currentPath.isEmpty {
                        let newStroke = DrawingStroke(
                            tool: currentTool,
                            points: currentPath,
                            color: currentColor,
                            thickness: currentThickness,
                            timestamp: Date()
                        )
                        strokes.append(newStroke)
                        currentPath = []
                    }
                    isDrawing = false
                }
        )
    }
    
    private func drawStroke(_ stroke: DrawingStroke, in context: GraphicsContext, size: CGSize) {
        guard stroke.points.count > 1 else { return }
        
        var path = Path()
        path.move(to: stroke.points[0])
        
        switch stroke.tool {
        case .pen, .mask:
            for i in 1..<stroke.points.count {
                path.addLine(to: stroke.points[i])
            }
        case .arrow:
            if stroke.points.count >= 2 {
                let start = stroke.points[0]
                let end = stroke.points[stroke.points.count - 1]
                drawArrow(from: start, to: end, in: &path)
            }
        case .text:
            // Text drawing would be handled separately
            break
        }
        
        context.stroke(
            path,
            with: .color(stroke.color),
            style: StrokeStyle(lineWidth: stroke.thickness, lineCap: .round, lineJoin: .round)
        )
    }
    
    private func drawCurrentPath(in context: GraphicsContext, size: CGSize) {
        guard currentPath.count > 1 else { return }
        
        var path = Path()
        path.move(to: currentPath[0])
        
        switch currentTool {
        case .pen, .mask:
            for i in 1..<currentPath.count {
                path.addLine(to: currentPath[i])
            }
        case .arrow:
            if currentPath.count >= 2 {
                let start = currentPath[0]
                let end = currentPath[currentPath.count - 1]
                drawArrow(from: start, to: end, in: &path)
            }
        case .text:
            break
        }
        
        context.stroke(
            path,
            with: .color(currentColor),
            style: StrokeStyle(lineWidth: currentThickness, lineCap: .round, lineJoin: .round)
        )
    }
    
    private func drawArrow(from start: CGPoint, to end: CGPoint, in path: inout Path) {
        path.move(to: start)
        path.addLine(to: end)
        
        // Calculate arrow head
        let angle = atan2(end.y - start.y, end.x - start.x)
        let arrowLength: CGFloat = 20
        let arrowAngle: CGFloat = .pi / 6
        
        let arrowPoint1 = CGPoint(
            x: end.x - arrowLength * cos(angle - arrowAngle),
            y: end.y - arrowLength * sin(angle - arrowAngle)
        )
        let arrowPoint2 = CGPoint(
            x: end.x - arrowLength * cos(angle + arrowAngle),
            y: end.y - arrowLength * sin(angle + arrowAngle)
        )
        
        path.move(to: end)
        path.addLine(to: arrowPoint1)
        path.move(to: end)
        path.addLine(to: arrowPoint2)
    }
}

// MARK: - State Management

class AnnotationViewModel: ObservableObject {
    @Published var currentTool: DrawingTool = .pen
    @Published var currentColor: Color = .black
    @Published var currentThickness: Double = 5.0
    @Published var strokes: [DrawingStroke] = []
    @Published var history: [[DrawingStroke]] = []
    @Published var historyIndex: Int = -1
    @Published var isDrawing: Bool = false
    @Published var baseImage: UIImage?
    @Published var generatedImage: UIImage?
    @Published var prompt: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var showImagePicker: Bool = false
    @Published var showExportSheet: Bool = false
    
    private let maxHistorySize = 50
    
    init() {
        // Initialize with empty state
        saveToHistory()
    }
    
    func saveToHistory() {
        // Remove any future history if we're not at the end
        if historyIndex < history.count - 1 {
            history = Array(history[0...historyIndex])
        }
        
        // Add current state to history
        history.append(strokes)
        historyIndex = history.count - 1
        
        // Limit history size
        if history.count > maxHistorySize {
            history.removeFirst()
            historyIndex -= 1
        }
    }
    
    func undo() {
        guard historyIndex > 0 else { return }
        historyIndex -= 1
        strokes = history[historyIndex]
    }
    
    func redo() {
        guard historyIndex < history.count - 1 else { return }
        historyIndex += 1
        strokes = history[historyIndex]
    }
    
    func clearCanvas() {
        strokes.removeAll()
        saveToHistory()
    }
    
    func canUndo: Bool {
        historyIndex > 0
    }
    
    func canRedo: Bool {
        historyIndex < history.count - 1
    }
}

// MARK: - API Service

class NanoBananaService: ObservableObject {
    private let baseURL = "https://your-nano-banana-backend.com"
    private let firebaseToken = "your-firebase-id-token-here"
    
    func generateImage(prompt: String, baseImage: UIImage, maskStrokes: [DrawingStroke]) async throws -> String {
        // Convert base image to base64
        guard let imageData = baseImage.jpegData(compressionQuality: 0.8) else {
            throw APIError.invalidImage
        }
        let base64Image = imageData.base64EncodedString()
        
        // Convert mask strokes to API format
        let maskStrokesAPI = maskStrokes.compactMap { stroke -> MaskStroke? in
            guard stroke.tool == .mask, !stroke.points.isEmpty else { return nil }
            let point = stroke.points[0] // Use first point for simplicity
            return MaskStroke(x: point.x, y: point.y, size: stroke.thickness)
        }
        
        // Create request
        let request = APIRequest(
            data: APIRequest.APIData(
                prompt: prompt,
                inputImage: [base64Image],
                numOfImages: 1,
                model: "NANO BANANA",
                maskStrokes: maskStrokesAPI,
                maskMode: true
            )
        )
        
        // Send generation request
        let requestId = try await sendGenerationRequest(request)
        
        // Poll for result
        return try await pollForResult(requestId: requestId)
    }
    
    private func sendGenerationRequest(_ request: APIRequest) async throws -> String {
        guard let url = URL(string: "\(baseURL)/api/image-editing/v1/generate") else {
            throw APIError.invalidURL
        }
        
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("Bearer \(firebaseToken)", forHTTPHeaderField: "Authorization")
        
        let jsonData = try JSONEncoder().encode(request)
        urlRequest.httpBody = jsonData
        
        let (data, response) = try await URLSession.shared.data(for: urlRequest)
        
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw APIError.requestFailed
        }
        
        let apiResponse = try JSONDecoder().decode(APIResponse.self, from: data)
        guard apiResponse.success, let requestId = apiResponse.requestId else {
            throw APIError.generationFailed
        }
        
        return requestId
    }
    
    private func pollForResult(requestId: String) async throws -> String {
        let maxAttempts = 30 // 5 minutes with 10-second intervals
        var attempts = 0
        
        while attempts < maxAttempts {
            try await Task.sleep(nanoseconds: 10_000_000_000) // 10 seconds
            
            guard let url = URL(string: "\(baseURL)/api/image-editing/v1/result") else {
                throw APIError.invalidURL
            }
            
            var urlRequest = URLRequest(url: url)
            urlRequest.httpMethod = "POST"
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            urlRequest.setValue("Bearer \(firebaseToken)", forHTTPHeaderField: "Authorization")
            
            let requestBody = ["requestId": requestId]
            let jsonData = try JSONEncoder().encode(requestBody)
            urlRequest.httpBody = jsonData
            
            let (data, response) = try await URLSession.shared.data(for: urlRequest)
            
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                throw APIError.requestFailed
            }
            
            let apiResponse = try JSONDecoder().decode(APIResponse.self, from: data)
            
            if let result = apiResponse.result {
                switch result.status {
                case "COMPLETED":
                    guard let outputURL = result.output else {
                        throw APIError.noOutputURL
                    }
                    return outputURL
                case "FAILED":
                    throw APIError.generationFailed
                default:
                    break
                }
            }
            
            attempts += 1
        }
        
        throw APIError.timeout
    }
    
    func downloadImage(from urlString: String) async throws -> UIImage {
        guard let url = URL(string: urlString) else {
            throw APIError.invalidURL
        }
        
        let (data, _) = try await URLSession.shared.data(from: url)
        guard let image = UIImage(data: data) else {
            throw APIError.invalidImage
        }
        
        return image
    }
}

enum APIError: Error, LocalizedError {
    case invalidURL
    case invalidImage
    case requestFailed
    case generationFailed
    case noOutputURL
    case timeout
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .invalidImage:
            return "Invalid image data"
        case .requestFailed:
            return "Request failed"
        case .generationFailed:
            return "Image generation failed"
        case .noOutputURL:
            return "No output URL received"
        case .timeout:
            return "Request timed out"
        }
    }
}

// MARK: - UI Components

struct ToolbarView: View {
    @ObservedObject var viewModel: AnnotationViewModel
    
    let colors: [Color] = [.black, .red, .blue, .green, .yellow, .purple, .orange, .pink]
    let thicknesses: [Double] = [1, 3, 5, 8, 12, 16, 20]
    
    var body: some View {
        VStack(spacing: 16) {
            // Tool Selection
            HStack(spacing: 20) {
                ForEach(DrawingTool.allCases, id: \.self) { tool in
                    Button(action: {
                        viewModel.currentTool = tool
                    }) {
                        Image(systemName: tool.icon)
                            .font(.title2)
                            .foregroundColor(viewModel.currentTool == tool ? .white : .primary)
                            .frame(width: 44, height: 44)
                            .background(
                                Circle()
                                    .fill(viewModel.currentTool == tool ? Color.blue : Color.gray.opacity(0.2))
                            )
                    }
                }
            }
            
            // Color Selection
            HStack(spacing: 12) {
                ForEach(colors, id: \.self) { color in
                    Button(action: {
                        viewModel.currentColor = color
                    }) {
                        Circle()
                            .fill(color)
                            .frame(width: 32, height: 32)
                            .overlay(
                                Circle()
                                    .stroke(Color.primary, lineWidth: viewModel.currentColor == color ? 3 : 1)
                            )
                    }
                }
            }
            
            // Thickness Selection
            HStack(spacing: 8) {
                ForEach(thicknesses, id: \.self) { thickness in
                    Button(action: {
                        viewModel.currentThickness = thickness
                    }) {
                        Circle()
                            .fill(Color.primary)
                            .frame(width: thickness * 2, height: thickness * 2)
                            .overlay(
                                Circle()
                                    .stroke(Color.blue, lineWidth: viewModel.currentThickness == thickness ? 2 : 0)
                            )
                    }
                }
            }
            
            // Action Buttons
            HStack(spacing: 16) {
                Button(action: {
                    viewModel.undo()
                }) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.title2)
                }
                .disabled(!viewModel.canUndo)
                
                Button(action: {
                    viewModel.redo()
                }) {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.title2)
                }
                .disabled(!viewModel.canRedo)
                
                Button(action: {
                    viewModel.clearCanvas()
                }) {
                    Image(systemName: "trash")
                        .font(.title2)
                        .foregroundColor(.red)
                }
            }
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(radius: 4)
    }
}

struct ImagePickerView: UIViewControllerRepresentable {
    @Binding var selectedImage: UIImage?
    @Binding var isPresented: Bool
    
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }
    
    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: ImagePickerView
        
        init(_ parent: ImagePickerView) {
            self.parent = parent
        }
        
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            parent.isPresented = false
            
            guard let result = results.first else { return }
            
            result.itemProvider.loadObject(ofClass: UIImage.self) { image, error in
                DispatchQueue.main.async {
                    if let image = image as? UIImage {
                        self.parent.selectedImage = image
                    }
                }
            }
        }
    }
}

struct PromptInputView: View {
    @Binding var prompt: String
    @Binding var isLoading: Bool
    let onGenerate: () -> Void
    
    var body: some View {
        VStack(spacing: 12) {
            TextField("Enter your AI generation prompt...", text: $prompt, axis: .vertical)
                .textFieldStyle(RoundedBorderTextFieldStyle())
                .lineLimit(3...6)
            
            Button(action: onGenerate) {
                HStack {
                    if isLoading {
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                    Text(isLoading ? "Generating..." : "Generate Image")
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.blue)
                .foregroundColor(.white)
                .cornerRadius(8)
            }
            .disabled(prompt.isEmpty || isLoading)
        }
        .padding()
    }
}

// MARK: - Main Views

struct AnnotationEditorView: View {
    @StateObject private var viewModel = AnnotationViewModel()
    @StateObject private var apiService = NanoBananaService()
    
    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                // Header
                HStack {
                    Button("Load Image") {
                        viewModel.showImagePicker = true
                    }
                    .buttonStyle(.bordered)
                    
                    Spacer()
                    
                    Button("Export") {
                        viewModel.showExportSheet = true
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
                
                // Main Content
                ZStack {
                    // Background Image
                    if let baseImage = viewModel.baseImage {
                        Image(uiImage: baseImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        Rectangle()
                            .fill(Color.gray.opacity(0.1))
                            .overlay(
                                Text("Load an image to start annotating")
                                    .foregroundColor(.gray)
                            )
                    }
                    
                    // Generated Image Overlay
                    if let generatedImage = viewModel.generatedImage {
                        Image(uiImage: generatedImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    }
                    
                    // Drawing Canvas
                    DrawingCanvas(
                        currentTool: $viewModel.currentTool,
                        currentColor: $viewModel.currentColor,
                        currentThickness: $viewModel.currentThickness,
                        strokes: $viewModel.strokes,
                        isDrawing: $viewModel.isDrawing
                    )
                    .onChange(of: viewModel.strokes) { _ in
                        viewModel.saveToHistory()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                
                // Toolbar
                ToolbarView(viewModel: viewModel)
                
                // Prompt Input
                PromptInputView(
                    prompt: $viewModel.prompt,
                    isLoading: $viewModel.isLoading
                ) {
                    Task {
                        await generateImage()
                    }
                }
            }
        }
        .sheet(isPresented: $viewModel.showImagePicker) {
            ImagePickerView(
                selectedImage: $viewModel.baseImage,
                isPresented: $viewModel.showImagePicker
            )
        }
        .actionSheet(isPresented: $viewModel.showExportSheet) {
            ActionSheet(
                title: Text("Export Options"),
                buttons: [
                    .default(Text("Save to Photos")) {
                        saveToPhotos()
                    },
                    .cancel()
                ]
            )
        }
        .alert("Error", isPresented: .constant(viewModel.errorMessage != nil)) {
            Button("OK") {
                viewModel.errorMessage = nil
            }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }
    
    private func generateImage() async {
        guard let baseImage = viewModel.baseImage else {
            viewModel.errorMessage = "Please load an image first"
            return
        }
        
        viewModel.isLoading = true
        viewModel.errorMessage = nil
        
        do {
            let outputURL = try await apiService.generateImage(
                prompt: viewModel.prompt,
                baseImage: baseImage,
                maskStrokes: viewModel.strokes
            )
            
            let generatedImage = try await apiService.downloadImage(from: outputURL)
            
            await MainActor.run {
                viewModel.generatedImage = generatedImage
                viewModel.isLoading = false
            }
        } catch {
            await MainActor.run {
                viewModel.errorMessage = error.localizedDescription
                viewModel.isLoading = false
            }
        }
    }
    
    private func saveToPhotos() {
        guard let image = viewModel.generatedImage ?? viewModel.baseImage else { return }
        
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
    }
}

// MARK: - App Entry Point

@main
struct AnnotationEditorApp: App {
    var body: some Scene {
        WindowGroup {
            AnnotationEditorView()
        }
    }
}