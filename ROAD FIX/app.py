"""RoadFix AI backend + authority dashboard.  Run:  uvicorn app:app --reload
Model: best.pt isi folder mein rakho. Na ho to DEMO mode chalta hai (nakli detection) taake baaqi system test ho sake."""
import os, io, math, random, sqlite3, time
import numpy as np
from fastapi import FastAPI, File, Form, UploadFile
from fastapi.responses import HTMLResponse
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from sklearn.cluster import DBSCAN

MODEL_PATH = "best.pt"
MERGE_RADIUS_M = 15          # is radius ke andar ki reports ek pothole maani jati hain
DB = "roadfix.db"
os.makedirs("uploads", exist_ok=True)

model = None
if os.path.exists(MODEL_PATH):
    from ultralytics import YOLO
    model = YOLO(MODEL_PATH)

# Authority table (shuru ke shehar, baad mein barha lo). Naam apni tasdeeq se check kar lena.
AUTHORITIES = [("Municipal Committee Bhakkar", 31.6334, 71.0654), ("Municipal Committee Layyah", 30.9693, 70.9427),
               ("Municipal Committee Mianwali", 32.5839, 71.5436), ("Municipal Corporation Sargodha", 32.0836, 72.6711)]
TYPE_W = {"D40": 1.0, "pothole": 1.0, "D20": 0.8, "D10": 0.5, "D00": 0.5}

def km(lat1, lon1, lat2, lon2):
    p = math.pi / 180
    a = math.sin((lat2-lat1)*p/2)**2 + math.cos(lat1*p)*math.cos(lat2*p)*math.sin((lon2-lon1)*p/2)**2
    return 12742 * math.asin(math.sqrt(a))

def authority_for(lat, lon):
    name, d = min(((n, km(lat, lon, a, b)) for n, a, b in AUTHORITIES), key=lambda x: x[1])
    return name if d <= 40 else "Unassigned (no authority nearby)"

def base_score(cls, conf, area_frac, accel):
    s = TYPE_W.get(cls, 0.5)*40 + min(area_frac*4, 1)*30 + min(accel/3, 1)*10
    return s * (0.7 + 0.3*conf)

def severity_label(score):
    return "High" if score >= 65 else "Medium" if score >= 35 else "Low"

def repair_days(sev, n_reports, pending):
    d = {"High": 3, "Medium": 7, "Low": 14}[sev]
    if n_reports >= 5: d -= 1
    return max(d + pending // 10, 1)

def detect(img_bytes):
    """Returns (class, confidence, area_fraction) of best detection, or None."""
    if model is None:   # DEMO mode
        return random.choice(["D40", "D40", "D20", "D10"]), round(random.uniform(.6, .97), 2), random.uniform(.02, .3)
    from PIL import Image
    im = Image.open(io.BytesIO(img_bytes)).convert("RGB")
    r = model.predict(im, conf=0.25, verbose=False)[0]
    if len(r.boxes) == 0: return None
    b = max(r.boxes, key=lambda x: float(x.conf))
    x1, y1, x2, y2 = b.xyxy[0].tolist()
    return model.names[int(b.cls)], float(b.conf), (x2-x1)*(y2-y1)/(im.width*im.height)

def db():
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
    c.execute("""CREATE TABLE IF NOT EXISTS reports(id INTEGER PRIMARY KEY, lat REAL, lon REAL, damage TEXT,
                 conf REAL, score REAL, status TEXT DEFAULT 'Pending', created REAL, image TEXT)""")
    return c

app = FastAPI(title="RoadFix AI")

# --- FIX 1: CORS - Chrome ko ijazat ---
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

@app.post("/api/report")
async def report(file: UploadFile = File(...), lat: float = Form(...), lon: float = Form(...), accel_spike: float = Form(0.0)):
    data = await file.read()
    det = detect(data)
    if det is None:
        return {"damage_found": False, "message": "Is photo mein pothole ya crack nahi mila"}
    cls, conf, area = det
    path = f"uploads/{int(time.time()*1000)}.jpg"; open(path, "wb").write(data)
    s = base_score(cls, conf, area, accel_spike)
    with db() as c:
        c.execute("INSERT INTO reports(lat,lon,damage,conf,score,created,image) VALUES(?,?,?,?,?,?,?)", (lat, lon, cls, conf, s, time.time(), path))
    return {"damage_found": True, "damage": cls, "confidence": f"{conf*100:.0f}%", "severity": severity_label(s),
            "authority": authority_for(lat, lon), "demo_mode": model is None}

# --- FIX 2: /predict - Tumhari App isi ko dhoond rahi thi ---
@app.post("/predict")
async def predict(file: UploadFile = File(...)):
    data = await file.read()
    det = detect(data)
    if det is None:
        return {"label": "No Damage", "prediction": "No Damage", "damage_found": False, "message": "Is photo mein pothole ya crack nahi mila"}
    cls, conf, area = det
    # Faisalabad default location taake dashboard me bhi aaye
    lat, lon = 31.4180, 73.0790
    path = f"uploads/{int(time.time()*1000)}.jpg"; open(path, "wb").write(data)
    s = base_score(cls, conf, area, 0.0)
    with db() as c:
        c.execute("INSERT INTO reports(lat,lon,damage,conf,score,created,image) VALUES(?,?,?,?,?,?,?)", (lat, lon, cls, conf, s, time.time(), path))
    return {
        "label": cls,
        "prediction": cls,
        "damage": cls,
        "damage_found": True,
        "confidence": conf,
        "confidence_text": f"{conf*100:.0f}%",
        "severity": severity_label(s),
        "authority": authority_for(lat, lon),
        "demo_mode": model is None
    }

@app.get("/api/clusters")
def clusters():
    rows = [dict(r) for r in db().execute("SELECT * FROM reports")]
    if not rows: return []
    X = np.radians([[r["lat"], r["lon"]] for r in rows])
    labels = DBSCAN(eps=MERGE_RADIUS_M/6371000, min_samples=1, metric="haversine", algorithm="ball_tree").fit_predict(X)
    out = []
    for k in set(labels):
        g = [r for r, l in zip(rows, labels) if l == k]
        n = len(g); lat = sum(r["lat"] for r in g)/n; lon = sum(r["lon"] for r in g)/n
        score = min(max(r["score"] for r in g) + min(n/10, 1)*20, 100)
        sev = severity_label(score); auth = authority_for(lat, lon)
        out.append({"ids": [r["id"] for r in g], "lat": lat, "lon": lon, "damage": max(g, key=lambda r: r["conf"])["damage"],
                    "confidence": round(sum(r["conf"] for r in g)/n*100), "n_reports": n, "score": round(score), "severity": sev,
                    "authority": auth, "status": g[-1]["status"], "image": max(g, key=lambda r: r["conf"])["image"]})
    pend = {}
    for o in out:
        if o["status"] != "Fixed": pend[o["authority"]] = pend.get(o["authority"], 0) + 1
    for o in out: o["est_repair_days"] = repair_days(o["severity"], o["n_reports"], pend.get(o["authority"], 0))
    return sorted(out, key=lambda o: -o["score"])   # repair priority list

class StatusIn(BaseModel):
    ids: list[int]; status: str

@app.post("/api/status")
def set_status(s: StatusIn):
    if s.status not in ("Pending", "In progress", "Fixed"): return {"ok": False}
    with db() as c:
        c.executemany("UPDATE reports SET status=? WHERE id=?", [(s.status, i) for i in s.ids])
    return {"ok": True}

@app.get("/", response_class=HTMLResponse)
def dashboard():
    if os.path.exists("dashboard.html"):
        return open("dashboard.html", encoding="utf-8").read()
    return "<h1>RoadFix Backend Chal Raha Hai!</h1><p>Dashboard file nahi mili, lekin API kaam kar rahi hai.</p>"
    