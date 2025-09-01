import Foundation
import WebRTC;


// Websocket Signaling - Responsible for sending and retrieving remote peer messages.

protocol WebSocketSignalingDelegate: AnyObject {
    func signalingDidConnect()
    func signalingDidDisconnect(error: Error?)
    func signalingDidReceiveMessage(_ message: String)
}

class Websocket_Signaling {
    private var webSocketTask: URLSessionWebSocketTask?
    private let session: URLSession
    weak var delegate: WebSocketSignalingDelegate?
    private var web_url: String;
    
    init(url : String) {
        self.session = URLSession(configuration: .default)
        self.web_url = url;
    }
    
    
    func update_url(url : String){
        self.web_url = url;
    }
    
    
    
    // connect websocket
    func connect() {
        guard let url = URL(string: web_url) else { return }
        webSocketTask = session.webSocketTask(with: url)
        webSocketTask?.resume()
        
        // Ping to confirm
        webSocketTask?.sendPing { [weak self] error in
            if let error = error {
                self?.delegate?.signalingDidDisconnect(error: error)
            } else {
                self?.delegate?.signalingDidConnect()
            }
        }
        
        listen()
    }
    
    
    func disconnect() {
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
    }

    
    
    // send outgoing message
    func send(message: String) {
        let wsMessage = URLSessionWebSocketTask.Message.string(message)
        webSocketTask?.send(wsMessage) { error in
            if let error = error {
                print("❌ Failed to send: \(error)")
            } else {
                print("📤 Sent: \(message)")
            }
        }
    }
    

    private func listen() {
        print("👂 Waiting for WebSocket message...")
        webSocketTask?.receive { [weak self] result in
            switch result {
            case .success(let message):
                switch message {
                case .string(let text):
                    print("📄 Received text message: \(text)")
                    self?.delegate?.signalingDidReceiveMessage(text)
                case .data(let data):
                    print("🧾 Received binary data of length: \(data.count)")
                    if let text = String(data: data, encoding: .utf8) {
                        print("📄 Converted binary to text: \(text)")
                        self?.delegate?.signalingDidReceiveMessage(text)
                    } else {
                        print("❌ Failed to convert binary message to string")
                    }
                @unknown default:
                    print("❓ Received unknown message type")
                }
            case .failure(let error):
                print("❌ WebSocket receive error: \(error)")
                self?.delegate?.signalingDidDisconnect(error: error)
            }
            // Continue listening
            self?.listen()
        }
    }
    
    
}
