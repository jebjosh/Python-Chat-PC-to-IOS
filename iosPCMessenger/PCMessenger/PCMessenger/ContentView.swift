import SwiftUI
import Foundation
import Combine

// MARK: - Message Models
struct ChatMessage: Identifiable, Codable {
    let id = UUID()
    let sender: String
    let senderType: String
    let message: String
    let timestamp: String
    
    enum CodingKeys: String, CodingKey {
        case sender, message, timestamp
        case senderType = "sender_type"
    }
}

struct WebSocketMessage: Codable {
    let type: String
    let clientType: String?
    let clientName: String?
    let message: String?
    let timestamp: String?
    
    enum CodingKeys: String, CodingKey {
        case type, message, timestamp
        case clientType = "client_type"
        case clientName = "client_name"
    }
}

// MARK: - WebSocket Manager
class WebSocketManager: ObservableObject {
    @Published var isConnected = false
    @Published var connectionStatus = "Disconnected"
    @Published var messages: [ChatMessage] = []
    
    private var webSocketTask: URLSessionWebSocketTask?
    private var urlSession = URLSession(configuration: .default)
    private let clientName = UIDevice.current.name
    
    func connect(to serverURL: String) {
        guard let url = URL(string: "ws://\(serverURL)") else {
            DispatchQueue.main.async {
                self.connectionStatus = "Invalid URL"
            }
            return
        }
        
        DispatchQueue.main.async {
            self.connectionStatus = "Connecting..."
        }
        
        webSocketTask = urlSession.webSocketTask(with: url)
        webSocketTask?.resume()
        
        // Start listening for messages
        receiveMessage()
        
        // Register with server
        register()
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if self.webSocketTask?.state == .running {
                self.isConnected = true
                self.connectionStatus = "Connected"
            } else {
                self.connectionStatus = "Connection failed"
            }
        }
    }
    
    func disconnect() {
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
        DispatchQueue.main.async {
            self.isConnected = false
            self.connectionStatus = "Disconnected"
        }
    }
    
    private func register() {
        let registrationMessage = WebSocketMessage(
            type: "register",
            clientType: "ios",
            clientName: clientName,
            message: nil,
            timestamp: nil
        )
        
        sendMessage(registrationMessage)
    }
    
    func sendChatMessage(_ messageText: String) {
        let chatMessage = WebSocketMessage(
            type: "chat_message",
            clientType: nil,
            clientName: nil,
            message: messageText,
            timestamp: ISO8601DateFormatter().string(from: Date())
        )
        
        sendMessage(chatMessage)
    }
    
    private func sendMessage(_ message: WebSocketMessage) {
        guard let webSocketTask = webSocketTask, webSocketTask.state == .running else {
            DispatchQueue.main.async {
                self.connectionStatus = "Not connected"
            }
            return
        }
        
        do {
            let jsonData = try JSONEncoder().encode(message)
            let jsonString = String(data: jsonData, encoding: .utf8) ?? ""
            let websocketMessage = URLSessionWebSocketTask.Message.string(jsonString)
            
            webSocketTask.send(websocketMessage) { error in
                if let error = error {
                    DispatchQueue.main.async {
                        self.connectionStatus = "Send error: \(error.localizedDescription)"
                    }
                }
            }
        } catch {
            DispatchQueue.main.async {
                self.connectionStatus = "Encoding error: \(error.localizedDescription)"
            }
        }
    }
    
    private func receiveMessage() {
        guard let webSocketTask = webSocketTask else { return }
        
        webSocketTask.receive { [weak self] result in
            switch result {
            case .success(let message):
                switch message {
                case .string(let text):
                    self?.handleReceivedMessage(text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) {
                        self?.handleReceivedMessage(text)
                    }
                @unknown default:
                    break
                }
                
                // Continue receiving messages
                self?.receiveMessage()
                
            case .failure(let error):
                DispatchQueue.main.async {
                    self?.isConnected = false
                    self?.connectionStatus = "Connection error: \(error.localizedDescription)"
                }
            }
        }
    }
    
    private func handleReceivedMessage(_ messageText: String) {
        guard let jsonData = messageText.data(using: .utf8) else { return }
        
        do {
            guard let jsonObject = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
                return
            }
            
            DispatchQueue.main.async {
                let messageType = jsonObject["type"] as? String ?? ""
                
                switch messageType {
                case "registration_confirmed":
                    self.connectionStatus = "Connected & Registered"
                    
                case "chat_message":
                    if let sender = jsonObject["sender"] as? String,
                       let senderType = jsonObject["sender_type"] as? String,
                       let message = jsonObject["message"] as? String,
                       let timestamp = jsonObject["timestamp"] as? String {
                        
                        let chatMessage = ChatMessage(
                            sender: sender,
                            senderType: senderType,
                            message: message,
                            timestamp: timestamp
                        )
                        
                        self.messages.append(chatMessage)
                    }
                    
                case "client_connected":
                    if let clientName = jsonObject["client_name"] as? String,
                       let clientType = jsonObject["client_type"] as? String {
                        self.connectionStatus = "\(clientName) (\(clientType)) connected"
                    }
                    
                case "client_disconnected":
                    if let clientName = jsonObject["client_name"] as? String,
                       let clientType = jsonObject["client_type"] as? String {
                        self.connectionStatus = "\(clientName) (\(clientType)) disconnected"
                    }
                    
                case "error":
                    if let errorMessage = jsonObject["message"] as? String {
                        self.connectionStatus = "Server error: \(errorMessage)"
                    }
                    
                default:
                    break
                }
            }
        } catch {
            DispatchQueue.main.async {
                self.connectionStatus = "Message parsing error: \(error.localizedDescription)"
            }
        }
    }
}

// MARK: - Main Content View
struct ContentView: View {
    @StateObject private var webSocketManager = WebSocketManager()
    @State private var serverAddress = "192.168.1.100:8765"
    @State private var messageText = ""
    @State private var showingConnectionSheet = false
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Header
                HeaderView(
                    isConnected: webSocketManager.isConnected,
                    connectionStatus: webSocketManager.connectionStatus,
                    showConnectionSheet: $showingConnectionSheet
                )
                
                // Messages List
                MessagesListView(messages: webSocketManager.messages)
                
                // Message Input
                MessageInputView(
                    messageText: $messageText,
                    isConnected: webSocketManager.isConnected,
                    sendAction: sendMessage
                )
            }
            .navigationTitle("PC-iPhone Messenger")
            .navigationBarHidden(true)
        }
        .sheet(isPresented: $showingConnectionSheet) {
            ConnectionView(
                serverAddress: $serverAddress,
                webSocketManager: webSocketManager,
                showingSheet: $showingConnectionSheet
            )
        }
        .onAppear {
            showingConnectionSheet = true
        }
    }
    
    private func sendMessage() {
        guard !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        
        webSocketManager.sendChatMessage(messageText)
        messageText = ""
    }
}

// MARK: - Header View
struct HeaderView: View {
    let isConnected: Bool
    let connectionStatus: String
    @Binding var showConnectionSheet: Bool
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Circle()
                        .fill(isConnected ? Color.green : Color.red)
                        .frame(width: 12, height: 12)
                    
                    Text(isConnected ? "Connected" : "Disconnected")
                        .font(.headline)
                        .foregroundColor(isConnected ? .green : .red)
                }
                
                Text(connectionStatus)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            
            Spacer()
            
            Button("Settings") {
                showConnectionSheet = true
            }
            .font(.system(size: 14))
        }
        .padding()
        .background(Color(UIColor.systemBackground))
        .shadow(radius: 1)
    }
}

// MARK: - Messages List View
struct MessagesListView: View {
    let messages: [ChatMessage]
    
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(messages) { message in
                        MessageBubbleView(message: message)
                            .id(message.id)
                    }
                }
                .padding()
            }
            .onChange(of: messages.count) { _ in
                if let lastMessage = messages.last {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        proxy.scrollTo(lastMessage.id, anchor: .bottom)
                    }
                }
            }
        }
    }
}

// MARK: - Message Bubble View
struct MessageBubbleView: View {
    let message: ChatMessage
    
    private var isFromPC: Bool {
        message.senderType == "pc"
    }
    
    private var formattedTime: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        
        if let date = ISO8601DateFormatter().date(from: message.timestamp) {
            return formatter.string(from: date)
        }
        return ""
    }
    
    var body: some View {
        HStack {
            if isFromPC {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(message.sender)
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        Spacer()
                        
                        Text(formattedTime)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    
                    Text(message.message)
                        .padding(12)
                        .background(Color(UIColor.systemGray5))
                        .cornerRadius(16)
                        .foregroundColor(.primary)
                }
                .frame(maxWidth: UIScreen.main.bounds.width * 0.75, alignment: .leading)
                
                Spacer()
            } else {
                Spacer()
                
                VStack(alignment: .trailing, spacing: 4) {
                    HStack {
                        Text(formattedTime)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        
                        Spacer()
                        
                        Text(message.sender)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    Text(message.message)
                        .padding(12)
                        .background(Color.blue)
                        .cornerRadius(16)
                        .foregroundColor(.white)
                }
                .frame(maxWidth: UIScreen.main.bounds.width * 0.75, alignment: .trailing)
            }
        }
    }
}

// MARK: - Message Input View
struct MessageInputView: View {
    @Binding var messageText: String
    let isConnected: Bool
    let sendAction: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            TextField("Type a message...", text: $messageText)
                .textFieldStyle(RoundedBorderTextFieldStyle())
                .onSubmit {
                    if isConnected {
                        sendAction()
                    }
                }
            
            Button(action: sendAction) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title2)
                    .foregroundColor(isConnected ? .blue : .gray)
            }
            .disabled(!isConnected || messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding()
        .background(Color(UIColor.systemBackground))
        .shadow(radius: 1)
    }
}

// MARK: - Connection View
struct ConnectionView: View {
    @Binding var serverAddress: String
    @ObservedObject var webSocketManager: WebSocketManager
    @Binding var showingSheet: Bool
    
    var body: some View {
        NavigationView {
            VStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Server Address")
                        .font(.headline)
                    
                    TextField("192.168.1.100:8765", text: $serverAddress)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    
                    Text("Enter your PC's IP address and port (default: 8765)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                VStack(spacing: 16) {
                    Button(action: connectToServer) {
                        HStack {
                            Image(systemName: webSocketManager.isConnected ? "checkmark.circle" : "network")
                            Text(webSocketManager.isConnected ? "Connected" : "Connect")
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(webSocketManager.isConnected ? Color.green : Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                    }
                    .disabled(webSocketManager.isConnected)
                    
                    if webSocketManager.isConnected {
                        Button(action: disconnect) {
                            HStack {
                                Image(systemName: "xmark.circle")
                                Text("Disconnect")
                            }
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.red)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                        }
                    }
                }
                
                Text("Status: \(webSocketManager.connectionStatus)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                
                Spacer()
                
                VStack(alignment: .leading, spacing: 8) {
                    Text("Instructions:")
                        .font(.headline)
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("1. Run the Python server on your PC")
                        Text("2. Enter your PC's IP address above")
                        Text("3. Tap Connect")
                        Text("4. Start messaging!")
                    }
                }
                .font(.system(size: 14))
                .foregroundColor(.secondary)
            }
            .padding()
            .navigationTitle("Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        showingSheet = false
                    }
                }
            }
        }
    }
    
    private func connectToServer() {
        webSocketManager.connect(to: serverAddress)
    }
    
    private func disconnect() {
        webSocketManager.disconnect()
    }
}

// MARK: - App Entry Point (Remove @main if you have an existing App.swift file)
// @main
struct MessengerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

// MARK: - Preview Provider
struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
