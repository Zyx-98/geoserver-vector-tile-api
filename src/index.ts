import express, { Request, Response } from "express";
import cors from "cors";
import axios from "axios";
import path from "path";
import compression from "compression";

const app = express();
const PORT = process.env.PORT || 3000;

const GEOSERVER_URL =
  process.env.GEOSERVER_URL || "http://localhost:8080/geoserver";
const WORKSPACE = process.env.WORKSPACE || "workspace";
const LAYER_NAME = 'points';

app.use(cors());
app.use(compression());

app.use(express.static(path.join(__dirname, "..", "public")));

app.get("/map", (req: Request, res: Response) => {
  res.sendFile(path.join(__dirname, "..", "public", "index.html"));
});

app.get("/health", (req: Request, res: Response) => {
  res.json({ status: "ok", timestamp: new Date().toISOString() });
});

app.get("/tiles/:z/:x/:y.pbf", async (req: Request, res: Response) => {
  const { z, x, y } = req.params;

  // Try different TILEMATRIXSET configurations
  const tilematrixConfigs = [
    { set: 'EPSG:900913', matrix: z },
    { set: 'EPSG:3857', matrix: z },
    { set: 'GoogleMapsCompatible', matrix: z },
    { set: 'EPSG:900913', matrix: `EPSG:900913:${z}` },
  ];

  for (let i = 0; i < tilematrixConfigs.length; i++) {
    const config = tilematrixConfigs[i];

    try {
      const tileUrl = `${GEOSERVER_URL}/spatial_workspace/gwc/service/wmts?REQUEST=GetTile&SERVICE=WMTS&VERSION=1.0.0&LAYER=spatial_workspace:china_points&STYLE=&TILEMATRIX=${config.matrix}&TILEMATRIXSET=${config.set}&FORMAT=application/vnd.mapbox-vector-tile&TILECOL=${x}&TILEROW=${y}`;

      if (i === 0) {
        console.log(`Fetching tile: ${z}/${x}/${y}`);
        console.log(`Trying TILEMATRIXSET: ${config.set}, TILEMATRIX: ${config.matrix}`);
        console.log(`Full URL: ${tileUrl}`);
      }

      const response = await axios.get(tileUrl, {
        responseType: "arraybuffer",
        timeout: 100000,
        headers: {
          Accept: "application/x-protobuf",
        },
      });

      // Debug: Check response content type
      console.log(`✅ Success with TILEMATRIXSET: ${config.set}`);
      console.log(`Response status: ${response.status}`);
      console.log(`Response content-type: ${response.headers['content-type']}`);
      console.log(`Response data length: ${response.data.byteLength} bytes`);

      // Check if response is actually PBF
      if (response.headers['content-type']?.includes('text/html') ||
          response.headers['content-type']?.includes('text/xml')) {
        console.error('⚠️ GeoServer returned HTML/XML instead of PBF!');
        console.error('Response preview:', Buffer.from(response.data).toString('utf8').substring(0, 500));

        // If this is the last config, return error
        if (i === tilematrixConfigs.length - 1) {
          return res.status(500).json({
            error: "Invalid tile format",
            message: "GeoServer returned HTML/XML instead of vector tile. Check your WMTS configuration."
          });
        }
        continue; // Try next config
      }

      res.set({
        "Content-Type": "application/x-protobuf",
        "Cache-Control": "public, max-age=3600",
        "Access-Control-Allow-Origin": "*",
      });

      return res.send(Buffer.from(response.data));

    } catch (error: any) {
      console.error(`❌ Failed with config ${i + 1}/${tilematrixConfigs.length} (${config.set}):`, error.message);

      // If this is the last config, return the error
      if (i === tilematrixConfigs.length - 1) {
        console.log("🚀 ~ All configurations failed, last error:", error);

        if (error.response?.status === 404) {
          return res.status(404).send("Tile not found");
        } else {
          return res.status(500).json({
            error: "Failed to fetch tile",
            message: `Tried ${tilematrixConfigs.length} configurations. Last error: ${error.message}`,
          });
        }
      }
      // Otherwise, try next config
    }
  }
});

app.get("/tiles/:layer/:z/:x/:y.pbf", async (req: Request, res: Response) => {
  const { layer, z, x, y } = req.params;

  try {
    const tileUrl = `${GEOSERVER_URL}/gwc/service/tms/1.0.0/ne:china_points@EPSG%3A4326@pbf/${z}/${x}/${y}.pbf`;
    console.log("🚀 ~ tileUrl:", tileUrl)

    console.log(`Fetching tile for layer ${layer}: ${z}/${x}/${y}`);

    const response = await axios.get(tileUrl, {
      responseType: "arraybuffer",
      timeout: 100000,
      headers: {
        Accept: "application/x-protobuf",
      },
    });

    res.set({
      "Content-Type": "application/x-protobuf",
      "Cache-Control": "public, max-age=3600",
      "Access-Control-Allow-Origin": "*",
    });

    res.send(Buffer.from(response.data));
  } catch (error: any) {
    console.error(
      `Error fetching tile ${layer}/${z}/${x}/${y}:`,
      error.message
    );
    res.status(error.response?.status || 500).json({
      error: "Failed to fetch tile",
      message: error.message,
    });
  }
});

app.get("/api/layers", async (req: Request, res: Response) => {
  try {
    const response = await axios.get(
      `${GEOSERVER_URL}/rest/workspaces/${WORKSPACE}/layers.json`,
      {
        auth: {
          username: process.env.GEOSERVER_USER || "admin",
          password: process.env.GEOSERVER_PASSWORD || "geoserver",
        },
      }
    );

    res.json(response.data);
  } catch (error: any) {
    console.error("Error fetching layers:", error.message);
    res.status(500).json({
      error: "Failed to fetch layers",
      message: error.message,
    });
  }
});

app.get("/api/layers/:layerName", async (req: Request, res: Response) => {
  const { layerName } = req.params;

  try {
    const response = await axios.get(
      `${GEOSERVER_URL}/rest/workspaces/${WORKSPACE}/layers/${layerName}.json`,
      {
        auth: {
          username: process.env.GEOSERVER_USER || "admin",
          password: process.env.GEOSERVER_PASSWORD || "geoserver",
        },
      }
    );

    res.json(response.data);
  } catch (error: any) {
    console.error(`Error fetching layer ${layerName}:`, error.message);
    res.status(error.response?.status || 500).json({
      error: "Failed to fetch layer info",
      message: error.message,
    });
  }
});

app.listen(PORT, () => {
  console.log(`Server running on port ${PORT}`);
  console.log(`GeoServer URL: ${GEOSERVER_URL}`);
  console.log(`Workspace: ${WORKSPACE}`);
  console.log(`Default Layer: ${LAYER_NAME}`);
  console.log(`Tile endpoint: http://localhost:${PORT}/tiles/{z}/{x}/{y}.pbf`);
});

export default app;
