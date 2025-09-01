import Foundation
import WebRTC


/*
Uses RTCPeerConnection to:
- Gather ICE candidates
- Manage offers and answers among peers
- Send media tracks
*/



class SessionStreamer: NSObject {
    weak var delegate : VideoStreamViewModel?
    public var peerConnection: RTCPeerConnection?
    private var localStream: RTCMediaStream?
    private var signaling: Websocket_Signaling
    // Factory to create tracks and connections
    private let factory: RTCPeerConnectionFactory
    private var offerRetryTimer: Timer?
    private var hasRemoteAnswer = false
    private let offerRetryInterval: TimeInterval = 5.0 // seconds
    
    
    init(signaling: Websocket_Signaling) {
        self.signaling = signaling
        self.factory = RTCPeerConnectionFactory()
        super.init()
        self.signaling.delegate = self;
    }
    
    
    var peerConnectionFactory: RTCPeerConnectionFactory {
        return self.factory
    }
    
    
    func startSignaling() {
        self.delegate?.setConnectionStatus("Connecting...");
        self.signaling.connect();
        self.beginOfferLoop();
    }
    
    
    
    
    func beginOfferLoop() {
            // Avoid duplicate timers
            offerRetryTimer?.invalidate()
            hasRemoteAnswer = false
            offerRetryTimer = Timer.scheduledTimer(withTimeInterval: offerRetryInterval, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                if !self.hasRemoteAnswer {
                    print("🔁 Retrying offer...")
                    self.createOffer()
                } else {
                    self.offerRetryTimer?.invalidate()
                    self.offerRetryTimer = nil
                    print("✅ Answer received, stopping offer retries")
                }
            }
            // Immediately send first offer
            createOffer()
    }
    
    
    // Sets up the RTCPeerConnection object:
    func setupConnection() {
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        config.iceServers = [RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])]
        config.continualGatheringPolicy = .gatherContinually
        config.audioJitterBufferMaxPackets = 20  // default is 50, reduce to ~20
        config.audioJitterBufferFastAccelerate = true
        config.iceServers = [
            RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])
        ]
        config.sdpSemantics = .unifiedPlan
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        self.peerConnection = factory.peerConnection(with: config, constraints: constraints, delegate: self)
    }

    
    
    // MARK: - Add Local Video Track
    func addLocalVideoTrack(_ videoTrack: RTCVideoTrack) {
        self.peerConnection?.add(videoTrack, streamIds: ["stream0"])
        print("🎥 Local video track added using Unified Plan")
    }


    func addLocalAudioTrack(_ audioTrack: RTCAudioTrack) {
        self.peerConnection?.add(audioTrack, streamIds: ["stream0"])
        print("🎙️ Local audio track added using Unified Plan")
    }
    
    
    
    // MARK: - Create and Send Offer
    func createOffer() {
        let constraints = RTCMediaConstraints(mandatoryConstraints: [
            "OfferToReceiveAudio": "true",
            "OfferToReceiveVideo": "true"
        ], optionalConstraints: [
            "maxWidth": "1920",
            "maxHeight": "1080",
            "maxFrameRate": "30"
        ])
        peerConnection?.offer(for: constraints) { [weak self] offer, error in
            guard let self = self, let offer = offer else {
                print("❌ Failed to create offer: \(error?.localizedDescription ?? "Unknown error")")
                return
            }
            self.peerConnection?.setLocalDescription(offer) { err in
                if let err = err {
                    print("❌ Failed to set local description: \(err.localizedDescription)")
                    return
                }
                print("✅ Local SDP set, sending offer")
                self.sendOffer(offer);
            }
        }
    }
    
    
    
    func sendOffer(_ offer: RTCSessionDescription) {
        let json: [String: Any] = [
            "type": "offer",
            "sdp": offer.sdp
        ]
        if let data = try? JSONSerialization.data(withJSONObject: json, options: []),
           let jsonString = String(data: data, encoding: .utf8) {
            _ = URLSessionWebSocketTask.Message.string(jsonString)
            signaling.send(message: jsonString)
            print("🔍 SDP Offer:\n\(offer.sdp)")
            print("📤 Sent offer: \(jsonString)")
        }
    }


    
    // MARK: - Send ICE Candidate over WebSocket
    private func sendCandidate(_ candidate: RTCIceCandidate) {
        let message: [String: Any] = [
            "type": "candidate",
            "sdpMid": candidate.sdpMid ?? "",
            "sdpMLineIndex": candidate.sdpMLineIndex,
            "candidate": candidate.sdp
        ]
        if let data = try? JSONSerialization.data(withJSONObject: message, options: []),
           let jsonString = String(data: data, encoding: .utf8) {
            signaling.send(message: jsonString)
        }
    }
    
    
    public func update_url(url : String) {
        self.signaling.update_url(url: url)
    }
    
    
    
    func killStream() {
        print("🛑 Killing current stream...")
        /// Stop offer retry timer
        offerRetryTimer?.invalidate()
        offerRetryTimer = nil
        hasRemoteAnswer = false
        /// Close PeerConnection
        if let pc = peerConnection {
            pc.close()
            pc.delegate = nil
            peerConnection = nil
            print("✅ PeerConnection closed")
        }
        signaling.disconnect() /// Disconnect WebSocket
        delegate?.setConnectionStatus("Disconnected 🛑")
    }
}



// MARK: - RTCPeerConnectionDelegate
extension SessionStreamer: RTCPeerConnectionDelegate {
    
    
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {
        print("🔄 Signaling state changed: \(stateChanged)")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        print("📡 Media stream added")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {
        print("❌ Media stream removed")
    }

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {
        print("🛠 Negotiation needed")
    }
    

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        print("🧊 ICE connection state changed: \(newState)")
        switch newState {
            case .connected:
                print("✅ ICE connected")
                delegate?.setConnectionStatus("Connected ✅")
            case .failed:
                delegate?.setConnectionStatus("ICE connection failed ❌")
            case .disconnected:
                delegate?.setConnectionStatus("Connection Lost ⚠️")
                startSignaling();
            case .completed:
                print("🏁 ICE checks completed")
            default:
                print("🔄 ICE state: \(newState)")
            }
    }


    
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        //print("❄️ ICE gathering state changed: \(newState)")
        if newState == .complete {
            print("Completed ICE gathering. All candidates generated.")
        }
        else if newState == .gathering {
            print("Now gathering ICE candidates...")
        }
        else if newState == .new {
            print("State is NEW")
        }
    }

    
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        print("📨 ICE candidate generated: \(candidate)")
        print("📨 Local ICE candidate generated:")
        print("    sdpMid: \(candidate.sdpMid ?? "nil")")
        print("    sdpMLineIndex: \(candidate.sdpMLineIndex)")
        print("    candidate: \(candidate.sdp)")
        sendCandidate(candidate)  // Make sure you define this method in your SessionStreamer
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {
        print("🚫 ICE candidates removed")
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
        print("📡 Data channel opened: \(dataChannel.label)")
        // Optionally store or set delegate for data channel
    }
    
}


// MARK: - WebSocketSignalingDelegate
extension SessionStreamer: WebSocketSignalingDelegate {
    func signalingDidConnect() {
        print("✅ WebSocket connected")
    }

    func signalingDidDisconnect(error: Error?) {
        print("❌ Signaling disconnected: \(String(describing: error))")
    }

    func signalingDidReceiveMessage(_ message: String) {
        guard let data = message.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String else {
            print("⚠️ Invalid signaling message")
            return
        }
        print("📩 Received signaling message of type: \(type)")
        switch type {
        case "answer":
            guard let sdp = json["sdp"] as? String else { return }
            let sessionDescription = RTCSessionDescription(type: .answer, sdp: sdp)
            if peerConnection == nil {
                print("‼ Peer connection not yet set up!")
            }
            peerConnection?.setRemoteDescription(sessionDescription, completionHandler: { error in
                if let error = error {
                    print("❌ Failed to set remote description: \(error)")
                } else {
                    print("✅ Remote SDP set")
                    self.hasRemoteAnswer = true
                }
            })

        case "candidate":
            guard let sdp = json["candidate"] as? String,
                  let sdpMid = json["sdpMid"] as? String,
                  let sdpMLineIndex = json["sdpMLineIndex"] as? Int32 else { return }
            let candidate = RTCIceCandidate(sdp: sdp, sdpMLineIndex: sdpMLineIndex, sdpMid: sdpMid)

            peerConnection?.add(candidate, completionHandler: { error in
                if let error = error {
                    print("❌ Failed to add ICE candidate: \(error)")
                } else {
                    print("✅ ICE candidate added")
                }
            })

        default:
            print("❓ Unknown message type: \(type)")
        }
    }
    
    
    
    
}
