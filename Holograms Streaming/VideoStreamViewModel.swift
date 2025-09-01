import Foundation
import AVFoundation
import WebRTC;
import AVKit;
import Vision;

protocol VisionImageProcessingDelegate: AnyObject { // Makes it so that we can send back data to theviewmodel
    func didProcessFrame(_ pixelBuffer: CVPixelBuffer)
}

class DummyCapturer: RTCVideoCapturer {}
 
class VideoStreamViewModel: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, VisionImageProcessingDelegate {
    @Published var currentFrame: NSImage?
    private let queue = DispatchQueue(label: "VideoStreamQueue")
    private var streamURL: String;
    private var localVideoSource: RTCVideoSource?;
    private var localVideoTrack: RTCVideoTrack?;
    private let video_session : AVCaptureSession;
    private var dummyCapturer : DummyCapturer;
    private let vision_image_processor: Vision_Image_Processing;
    private let websocket_signaler : Websocket_Signaling;
    private let sessionStreamer: SessionStreamer;
    @Published var connectionStatus: String = "Select ID to start streaming ⬇️";
    private var forceBitRate : Bool = true;
    
    
    // Initialization
    override init() {
        self.streamURL = "wss://koppelow.com:3003/holostream";
        self.currentFrame = NSImage();
        self.vision_image_processor = Vision_Image_Processing();
        self.video_session = AVCaptureSession();
        self.websocket_signaler = Websocket_Signaling(url: streamURL);
        self.sessionStreamer = SessionStreamer(signaling: websocket_signaler);
        self.dummyCapturer = DummyCapturer();
        super.init();
        self.setupLocalSettings();
        self.prepareStreaming(); // Setup streaming settings
    }
    
    
    // MARK: Online streaming logic:
    
    
    func stream(user_id : String) {
        if let id = Int(user_id) {
            switch id {
            case 1:
                self.streamURL = "wss://koppelow.com:3004/holostream2";
            default:
                self.streamURL = "wss://koppelow.com:3003/holostream";
            }
            self.sessionStreamer.update_url(url : self.streamURL);
            self.sessionStreamer.startSignaling();
        }
    }
    
    
    func setupLocalSettings() {
        self.configureCamera()
        self.vision_image_processor.delegate = self
        self.sessionStreamer.delegate = self
    }
    
    

    // Setup local settings and devices
    func prepareStreaming() {
        self.sessionStreamer.setupConnection();
        self.linkVideoAndAudio()
        self.start_performance_data_feed()
        if (forceBitRate) {
            force_bit_rate();
        }
    }
    
    
    
    func setConnectionStatus(_ status: String) {
        self.connectionStatus = status
    }
    
    
    func resetStream() {
        self.sessionStreamer.killStream();
        self.prepareStreaming();
    }
    
    
    // Add video and audio track transfers to WebRTC
    private func linkVideoAndAudio() {
        self.localVideoSource = sessionStreamer.peerConnectionFactory.videoSource()
        if let videoSource = self.localVideoSource {
            self.localVideoTrack = sessionStreamer.peerConnectionFactory.videoTrack(
                with: videoSource,
                trackId: "video0"
            )
        }
        /// Add video track to peer connection
        if let track = self.localVideoTrack {
            self.sessionStreamer.addLocalVideoTrack(track)
            print("🎥 Local video track added to peer connection")
        } else {
            print("⚠️ Failed to create local video track")
        }
        self.dummyCapturer.delegate = self.localVideoSource;
        /// audio
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: nil,
            optionalConstraints: [
                // Acoustic Echo Cancellation
                "googEchoCancellation": "true",
        
                // Automatic Gain Control
                "googAutoGainControl": "true",
                
                // Noise Suppression
                "googNoiseSuppression": "true",
                
                // High-pass filter (removes very low freq rumble)
                "googHighpassFilter": "true",
                
                // Typing noise detection
                "googTypingNoiseDetection": "true",
                
                // Experimental: accelerates jitter buffer reaction (lower latency on stable nets)
                "audioJitterBufferFastAccelerate": "true",
                
                // Allows very low levels of playout delay (experimental, may cause glitches)
                "googAudioMirroring": "false",
                
                "googAudioPlayoutDelayMs": "0",
                
                "opusfec": "false",
                
                "usedtx": "false"
            ]
        )
        let audioSource = sessionStreamer.peerConnectionFactory.audioSource(with: constraints)
        let audioTrack = sessionStreamer.peerConnectionFactory.audioTrack(with: audioSource, trackId: "audio0")
        sessionStreamer.addLocalAudioTrack(audioTrack)
        print("🎙️ Local audio track (microphone) added to peer connection")
    }
    
    
    
    // The viewmodel receives a ready image buffer, and sends it online.
    func didProcessFrame(_ pixelBuffer: CVPixelBuffer) {
        guard dummyCapturer.delegate != nil else {
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            /// Time to send the frame online 🛜 :
            if let source = self.localVideoSource {
                let rtcPixelBuffer = RTCCVPixelBuffer(pixelBuffer: pixelBuffer)
                let timeStampNs = Int64(CACurrentMediaTime() * 1_000_000_000)
                let rtcFrame = RTCVideoFrame(buffer: rtcPixelBuffer, rotation: ._0, timeStampNs: timeStampNs)
                DispatchQueue.main.async {
                    /// ↓ Send the video frame to the connected peer ☑
                    source.capturer(self.dummyCapturer, didCapture: rtcFrame)
                }
            }
            /// Show the frame on the local PC so that the user can see themselves. 💻
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            DispatchQueue.main.async { [weak self] in
                let rep = NSCIImageRep(ciImage: ciImage)
                let nsImage = NSImage(size: rep.size)
                nsImage.addRepresentation(rep)
                self?.currentFrame = nsImage
            }
        }
    }

    
    
    // setting up and enabling the video camera
    func configureCamera() {
        print("setting up camera device...")
            guard let camera = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: camera) else {
                print("⚠️ Could not set up camera")
                return
            }
            /// Configuring streaming settings.
            video_session.beginConfiguration()
            if video_session.canSetSessionPreset(.hd1280x720) { /// setting video quality presets
                video_session.sessionPreset = .hd1280x720
            } else if video_session.canSetSessionPreset(.hd1920x1080) {
                video_session.sessionPreset = .hd1920x1080
            }

            if video_session.canAddInput(input) {
                video_session.addInput(input)
            }
            let output = AVCaptureVideoDataOutput()
            output.setSampleBufferDelegate(self, queue: queue)
            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            if video_session.canAddOutput(output) {
                video_session.addOutput(output)
            }
            video_session.commitConfiguration()
            video_session.startRunning()
            print("📷 Camera configured and running")
    }
    

    // capture the output of the AV
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        vision_image_processor.processFrame(pixelBuffer: pixelBuffer)
    }
    
    
    private func collect_performance_data() {
        sessionStreamer.peerConnection?.statistics { report in
            for stat in report.statistics.values {
                //print("📊 Stat ID: \(stat.id), type: \(stat.type)")
                if stat.type == "outbound-rtp" && stat.id.contains("RTCOutboundRTPVideoStream") {
                    print("👀 Sent frames: \(stat.values["framesEncoded"] ?? "n/a" as NSObject)")
                    print("📦 Bytes sent: \(stat.values["bytesSent"] ?? "n/a" as NSObject)")
                }
                /*for (key, value) in stat.values {
                    print("   • \(key): \(value)")
                }*/
            }
        }
    }
    
    private func start_performance_data_feed() {
        Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { _ in
            self.collect_performance_data()
            print(self.sessionStreamer.peerConnection?.iceConnectionState.rawValue as Any)
        }
    }

    
    private func force_bit_rate() {
        if let sender = sessionStreamer.peerConnection?
            .senders
            .first(where: { $0.track == self.localVideoTrack }) {

            let params = sender.parameters
            if let encoding = params.encodings.first {
                encoding.minBitrateBps = NSNumber(value: 500_000) // 2 Mbps floor
                encoding.maxBitrateBps = NSNumber(value: 2_000_000) // 4 Mbps ceiling
                encoding.maxFramerate = 30
                
            }
            sender.parameters = params
        }
    }
}

