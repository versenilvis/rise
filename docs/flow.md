<img width="2354" height="659" alt="image" src="https://github.com/user-attachments/assets/692c241e-87e4-4467-a433-047dca7b9fe0" />

#### 1. Ingest
- OBS config:
```yaml
server: rtmps://ingest.rise.example/live
stream_key: rise_abc123
```

- Pipeline:

https://github.com/bluenviron/mediamtx

```
OBS
 │
 │ RTMPS
 ▼
MediaMTX
 │
 │ RTMP localhost
 ▼
RISE Processing Pipeline
```

#### 2. Demux
- OBS doesn't give us PNG/JPEG
- It sends a compressed and packaged data stream, which contains video, audio and metadata

Example:
```
Incoming stream

[V1][A1][A2][V2][A3][V3][A4][A5][V4]
```
[V] = video packet
[A] = audio packet

- Pipeline:
```
                  Demux
                    │
          ┌─────────┴─────────┐
          ▼                   ▼
     Video packets        Audio packets

    [V1][V2][V3]       [A1][A2][A3][A4]
```

- Each packet has timing information included
--> We will use this information to synchronize after AI has finished processing

#### 3. Decode
- Pipeline:
```
H.264 Packet
      │
      ▼
   Decoder
      │
      ▼
Raw Video Frame
```

- IN PLAN: 
RGB
```
Frame 1280 × 720

[
  [[R,G,B], [R,G,B], ...],
  [[R,G,B], [R,G,B], ...],
  ...
]
```
1280 × 720 × 3 bytes
= 2.76 MB/frame

30fps = 83MB

```
H.264
  │
NVDEC
  │
NV12 GPU Buffer (Or CPU)
  │
Color Conversion
  │
RGB Tensor
  │
AI Model
```

#### 4. Audio

Timestamp + Buffer + Common Clock

| Term                         | Meaning                                                       |
| ---------------------------- | ------------------------------------------------------------- |
| PTS - Presentation Timestamp | The point in time when a frame or audio needs to be presented |
| DTS - Decoding Timestamp     | When data needs to be decrypted                               |

Before upscaling
```
Frame 0
PTS = 0ms
AI processing = 18ms

Frame 1
PTS = 33.33ms
AI processing = 24ms

Frame 2
PTS = 66.67ms
AI processing = 15ms
```

After upscaling

| Frame | Original PTS | AI processing complete at | Output PTS |
| ----- | -----------: | ------------------------: | ---------: |
| 0     |          0ms |                      18ms |        0ms |
| 1     |      33.33ms |                   57.33ms |    33.33ms |
| 2     |      66.67ms |                   81.67ms |    66.67ms |

**The time at which AI finishes processing must not be used as the timestamp for the new presentation.**

In the actual implementation, it is also necessary to convert the time base accurately, keep the timestamp relationship between the two tracks and let the encoder create the appropriate DTS.

Stream needs to be delayed but audio and Video are still synchronized

#### 5. AI upscale

#### 6. Encode
- Pipeline:
```
RGB Tensor 1080p
        │
        ▼
  NV12 Conversion
        │
        ▼
      NVENC
        │
        ▼
 H.264 Video Packets
```

```
Time ───────────────────────────────►

Decode    [F1][F2][F3][F4][F5]
AI            [--F1--][--F2--][--F3--]
Encode                [F1]    [F2]
```
#### 7. Mux and publish
```
Video ──────┐
            ├──► FLV Muxer ───► RTMPS ───► YouTube
Audio ──────┘
```
