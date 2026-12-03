// Regression tests for the fixed findings in docs/security.md; each name starts with its finding ID.
// Don't delete or loosen them to make the suite green.
const fs = require("fs");
const os = require("os");
const path = require("path");
const app = require("./server");
const { getRoute, RouteError } = require("./process_route");

function writeFile(contents) {
  const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "gr-sec-")), "r.gpx");
  fs.writeFileSync(file, contents);
  return file;
}
const trkpt = (lat, lon, inner = "") => `<trkpt lat="${lat}" lon="${lon}">${inner}</trkpt>`;
const gpx = (trkpts) =>
  `<?xml version="1.0"?><gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1"><trk><trkseg>${trkpts}</trkseg></trk></gpx>`;

let server;
let base;
beforeAll((done) => {
  server = app.listen(0, "127.0.0.1", () => {
    base = `http://127.0.0.1:${server.address().port}`;
    done();
  });
});
afterAll((done) => {
  server.close(done);
});

function upload(contents, fields = {}) {
  const form = new FormData();
  form.append("gpxFile", new Blob([contents]), "run.gpx");
  for (const [k, v] of Object.entries(fields)) form.append(k, v);
  return fetch(`${base}/api/runs/upload`, { method: "POST", body: form });
}

describe("SECURITY fixed (regression tests)", () => {
  test("H1: timestamps that jump forward then back can't get past the 24h cap", () => {
    // The last point is 4s after the first, but the jump to +25h would make interpolateRoute build
    // 25h of ticks. Before the fix, a year-9999 timestamp let one 499-byte upload exhaust the heap
    // and kill the server (exit 134).
    const times = ["2026-01-01T00:00:00Z", "2026-01-02T01:00:00Z", "2026-01-01T00:00:02Z", "2026-01-01T00:00:03Z", "2026-01-01T00:00:04Z"];
    const file = writeFile(gpx(times.map((t, i) => trkpt(-27.47 + i * 0.001, 153, `<time>${t}</time>`)).join("")));
    expect(() => getRoute(file, "00:00")).toThrow(RouteError);
  }, 30000);

  test("H2: a long coordinate attribute is rejected quickly (no regex backtracking)", () => {
    // The old /\d+\.?\d*/ backtracked quadratically: 40k digits took 5s, 1MB would take ~1h,
    // blocking the event loop for every user.
    const file = writeFile(gpx(trkpt("1".repeat(30000) + "x", 153) + [1, 2, 3, 4].map((i) => trkpt(-27.47 + i * 0.001, 153)).join("")));
    const start = Date.now();
    expect(() => getRoute(file, "05:00")).toThrow(RouteError);
    expect(Date.now() - start).toBeLessThan(250);
  }, 30000);

  test("H3: a tiny upload can't make the server build a huge response", async () => {
    // 5 points, 14.4km, slowest pace: ~600 bytes in. Before the fix: 31MB of JSON out (and ~250MB
    // of server memory); now a point a second, which the app fills in.
    const small = gpx([0, 1, 2, 3, 4].map((i) => trkpt(-27.47 + i * 0.0323, 153)).join(""));
    const res = await upload(small, { pace: "99:59" });
    const body = await res.arrayBuffer();
    expect(body.byteLength).toBeLessThan(5e6);
  }, 60000);

  test("H3: uploads with more form fields than the app sends are rejected", async () => {
    // The app sends pace and elevation. Before the fix multer had no field-count limit, so
    // 300 x 1MB fields were held in memory (server RSS 60MB -> 489MB) before being rejected.
    const fields = { pace: "05:00" };
    for (let i = 0; i < 50; i++) fields[`junk${i}`] = "x";
    const res = await upload(gpx([0, 1, 2, 3, 4].map((i) => trkpt(-27.47 + i * 0.001, 153)).join("")), fields);
    expect(res.status).toBe(400);
  });

  // Last: it uses up this address's uploads for the minute.
  test("H3: one address can't upload more than 30 times a minute", async () => {
    const statuses = [];
    for (let i = 0; i < 31; i++) statuses.push((await fetch(`${base}/api/runs/upload`, { method: "POST" })).status);
    expect(statuses.at(-1)).toBe(429);
  });
});
