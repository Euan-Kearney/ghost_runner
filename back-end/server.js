const express = require("express");
const multer = require("multer");
const cors = require("cors");
const fs = require("fs");
const os = require("os");
const { getRoute, sampleRoute, SAMPLE_TICKS, RouteError } = require("./process_route.js");

const app = express();
app.use(cors());

// shortcut: in-memory, per process. Behind a proxy set "trust proxy" so req.ip is the client's;
// use a shared store if there's ever more than one process.
const UPLOADS_PER_MINUTE = 30;
const uploads = new Map(); // ip -> { start, count }
setInterval(() => {
  for (const [ip, w] of uploads) if (Date.now() - w.start >= 60000) uploads.delete(ip);
}, 60000).unref();
function rateLimit(req, res, next) {
  let w = uploads.get(req.ip);
  if (!w || Date.now() - w.start >= 60000) uploads.set(req.ip, (w = { start: Date.now(), count: 0 }));
  if (++w.count > UPLOADS_PER_MINUTE) return res.status(429).json({ error: "Too many uploads: try again in a minute" });
  next();
}

// Store uploads in the OS temp dir, deleted after processing.
const upload = multer({
  dest: os.tmpdir(),
  // 20MB safety cap; the app sends one file plus pace and elevation, each a few bytes.
  limits: { fileSize: 20 * 1024 * 1024, files: 1, fields: 2, fieldSize: 64 },
  fileFilter: (req, file, cb) => {
    if (!file.originalname.toLowerCase().endsWith(".gpx")) {
      return cb(new Error("Only .gpx files are accepted"));
    }
    cb(null, true);
  },
});

app.get("/", (req, res) => {
  res.send("Server is working!");
});

app.post("/api/runs/upload", rateLimit, upload.single("gpxFile"), (req, res) => {
  if (!req.file) {
    return res.status(400).json({ error: "No file uploaded" });
  }
  try {
    const { route, ...flags } = getRoute(req.file.path, req.body?.pace, req.body?.elevation === "true");
    // A point a second: a 20th of the JSON (31MB -> 1.5MB for a day). `ticks` lets the app rebuild the rest.
    res.json({ ...flags, route: route && sampleRoute(route, SAMPLE_TICKS), ticks: route?.length, step: SAMPLE_TICKS });
  } catch (err) {
    if (err instanceof RouteError) {
      res.status(400).json({ error: err.message });
    } else {
      console.error(err);
      res.status(500).json({ error: "Failed to process route" });
    }
  } finally {
    fs.unlink(req.file.path, () => {}); // cleanup temp file either way
  }
});

// Multer errors (bad file type, too large) land here instead of crashing.
// Express needs all 4 arguments to treat this as an error handler.
// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  res.status(400).json({ error: err.message });
});

if (require.main === module) {
  app.listen(3000, () => console.log("Server running on port 3000"));
}

module.exports = app;
