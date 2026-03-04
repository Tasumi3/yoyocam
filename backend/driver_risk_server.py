import cv2
import numpy as np
import uvicorn
from fastapi import FastAPI, UploadFile, File
from fastapi.responses import JSONResponse
from ultralytics import YOLO

app = FastAPI()

yolo_model = YOLO("yolov8n.pt")

# Global state for speed calculation (risk dashboard)
previous_boxes = []

# ─── Helper: Risk Logic ───────────────────────────────────────────────────────

def calculate_proximity(boxes, frame_height):
    main_vehicle_y = frame_height
    distances = [abs(main_vehicle_y - (y + h // 2)) for x, y, w, h in boxes]
    return min(distances) if distances else float("inf")

def calculate_speed(prev_boxes, current_boxes, fps):
    if not prev_boxes or not current_boxes:
        return 0
    speeds = [
        float(np.linalg.norm(np.array([x1, y1]) - np.array([x2, y2])) * fps)
        for (x1, y1, _, _), (x2, y2, _, _) in zip(prev_boxes, current_boxes)
    ]
    return sum(speeds) / len(speeds) if speeds else 0

def determine_risk_level(proximity, speed):
    if proximity < 50 and speed > 25:
        return "Danger"
    elif proximity < 120 and speed > 15:
        return "Caution"
    else:
        return "Safe"

ASSUMED_FPS = 5.0  # ~2fps from mobile

# ─── Endpoint 1: Vehicle Risk Dashboard ──────────────────────────────────────

@app.post("/process_frame")
async def process_frame(file: UploadFile = File(...)):
    global previous_boxes

    contents = await file.read()
    nparr = np.frombuffer(contents, np.uint8)
    frame = cv2.imdecode(nparr, cv2.IMREAD_COLOR)

    if frame is None:
        return JSONResponse(status_code=400, content={"error": "Invalid image"})

    frame_height = frame.shape[0]

    results = yolo_model(frame)

    # Count vehicles: COCO IDs 2=car, 3=motorcycle, 5=bus, 7=truck
    # Also fall back to ALL detected objects if no vehicles found (useful for testing indoors)
    vehicle_classes = {2, 3, 5, 7}
    boxes = []
    for i, cls_tensor in enumerate(results[0].boxes.cls):
        if int(cls_tensor) in vehicle_classes:
            xywh = results[0].boxes.xywh[i].tolist()
            boxes.append((int(xywh[0]), int(xywh[1]), int(xywh[2]), int(xywh[3])))

    # If no vehicles detected, use all detected objects so proximity/speed still update
    if not boxes:
        for i in range(len(results[0].boxes.cls)):
            xywh = results[0].boxes.xywh[i].tolist()
            boxes.append((int(xywh[0]), int(xywh[1]), int(xywh[2]), int(xywh[3])))

    proximity = calculate_proximity(boxes, frame_height)
    speed = calculate_speed(previous_boxes, boxes, ASSUMED_FPS)
    previous_boxes = boxes.copy()
    risk_level = determine_risk_level(proximity, speed)

    prox_safe = float(proximity) if proximity != float("inf") else -1.0

    return {
        "risk_level": risk_level,
        "proximity": round(prox_safe, 2),
        "speed": round(speed, 2),
        "vehicles_detected": len(boxes)
    }

# ─── Endpoint 2: General Object Detection ─────────────────────────────────────

@app.post("/detect_objects")
async def detect_objects(file: UploadFile = File(...)):
    contents = await file.read()
    nparr = np.frombuffer(contents, np.uint8)
    frame = cv2.imdecode(nparr, cv2.IMREAD_COLOR)

    if frame is None:
        return JSONResponse(status_code=400, content={"error": "Invalid image"})

    results = yolo_model(frame)

    detections = []
    for box, cls, conf in zip(
        results[0].boxes.xywh,
        results[0].boxes.cls,
        results[0].boxes.conf
    ):
        class_name = yolo_model.names[int(cls)]
        confidence = round(float(conf) * 100, 1)
        detections.append({
            "label": class_name,
            "confidence": confidence,
        })

    # Sort by confidence descending
    detections.sort(key=lambda d: d["confidence"], reverse=True)

    # Deduplicate: keep highest confidence per label
    seen = set()
    unique_detections = []
    for d in detections:
        if d["label"] not in seen:
            seen.add(d["label"])
            unique_detections.append(d)

    return {"detections": unique_detections}


if __name__ == "__main__":
    uvicorn.run(app, host="0.0.0.0", port=8000)
