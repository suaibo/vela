/* ==========================================================================
   Vela — Handcrafted Museum-Grade 3D PBR Sailboat & Mirror Still Water
   "30% Realism" Craft Architecture (Three.js r170, zero external assets):
   1. Procedural 1024px PBR Sailcloth Maps (albedo + bump/normal + roughness +
      thickness/transmission): stitched horizontal sail panels, 4 tapered curved
      battens, corner reinforcement patches, fine woven linen/mineral micro-grain,
      and subtle organic wind-tension creases near tack & clew.
   2. Authentic Yacht Rigging & Fittings: brushed-titanium tapered mast, swept
      spreaders, hairline tensioned forestay, backstay & side shrouds, curved
      boom with gooseneck fitting.
   3. Handcrafted Crescent Hull with recessed planked warm-teak/smoked-walnut
      deck inlay & subtle waterline boot-stripe.
   4. Custom Studio Softbox + Black Negative-Fill HDRI IBL (100% identical 3D
      vessel across White Porcelain #F3F3EE & Obsidian #0A0B0A).
   5. Heavy-keel moored physics, constant 248px stage scale, & 4-state machine
      (Idle / Listening / Thinking / Word Infused bioluminescent drop & ripple).
   ========================================================================== */

import * as THREE from './vendor/three.module.min.js';

// Independent streams keep the idle poster and every live launch aligned.
function stageRandom(seed) {
  return () => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 4294967296;
  };
}
/**
 * Generates genuinely realistic 1024px procedural PBR Woven Sailcloth Maps:
 * - map:          cross-cut woven Dacron/linen panels, double-needle zig-zag
 *                 seams, tapered batten pockets, layered corner patches & brass cringles
 * - normalMap:    TRUE tangent-space RGB normal map (Sobel from physical heightfield)
 *                 capturing woven canvas grain, raised seam overlaps, battens & tension folds
 * - roughnessMap: authentic matte cloth roughness (0.76..0.96 -> ZERO plastic/glass shine!)
 * - backlitMap:   physical single-vs-double-layer cloth translucency mask (seams,
 *                 battens & reinforced corners block backlight naturally like real fabric!)
 */
function createSailPBRTextures({ isMain = true }) {
  const size = 1024;

  const albedoCanvas = document.createElement('canvas');
  const roughCanvas = document.createElement('canvas');
  const backlitCanvas = document.createElement('canvas');
  const heightCanvas = document.createElement('canvas');
  const normalCanvas = document.createElement('canvas');
  albedoCanvas.width = roughCanvas.width = backlitCanvas.width = heightCanvas.width = normalCanvas.width = size;
  albedoCanvas.height = roughCanvas.height = backlitCanvas.height = heightCanvas.height = normalCanvas.height = size;

  const actx = albedoCanvas.getContext('2d');
  const rctx = roughCanvas.getContext('2d');
  const tctx = backlitCanvas.getContext('2d');
  const hctx = heightCanvas.getContext('2d');
  const nctx = normalCanvas.getContext('2d');

  // 1. Base woven cloth pixels (multi-scale canvas weave + ripstop threads + natural linen slub + corner drape folds)
  const aImg = actx.createImageData(size, size);
  const rImg = rctx.createImageData(size, size);
  const tImg = tctx.createImageData(size, size);
  const hImg = hctx.createImageData(size, size);
  const ad = aImg.data, rd = rImg.data, td = tImg.data, hd = hImg.data;

  const panelCount = isMain ? 6 : 5;

  for (let y = 0; y < size; y++) {
    const v = y / size;
    const panelIdx = Math.floor(v * panelCount);
    // Natural panel-to-panel cloth batch variation
    const panelShift = ((panelIdx * 37) % 5 - 2) * 2.8;
    // Macro horizontal weft yarn rhythm (clearly legible woven fabric texture!)
    const weftMacro = Math.sin(y * 1.15);
    const ripY = (y % 18 === 0) ? 1.0 : 0.0;
    // Organic natural linen slub thread along weft
    const slubRow = Math.sin(y * 0.27 + Math.sin(y * 0.07) * 3.0) * 0.5 + 0.5;

    for (let x = 0; x < size; x++) {
      const u = x / size;
      const idx = (y * size + x) * 4;

      // Cross-woven canvas warp/weft interlock + subtle ripstop reinforcement grid
      const warpMacro = Math.sin(x * 1.15);
      const ripX = (x % 18 === 0) ? 1.0 : 0.0;
      const weave = (warpMacro * weftMacro) * 0.65 + (warpMacro + weftMacro) * 0.18;
      const ripstop = Math.max(ripX, ripY) * 0.45;

      // Organic micro fiber grain
      const hash = Math.sin(x * 12.9898 + y * 78.233) * 43758.5453;
      const speck = (hash - Math.floor(hash) - 0.5);

      // Realistic fabric tension creases fanning softly from Tack (0,1), Clew (1,1) & Head (0,0)
      const dxTack = u, dyTack = 1.0 - v;
      const distTack = Math.hypot(dxTack, dyTack);
      const angTack = Math.atan2(dyTack, dxTack + 0.005);
      const foldTack = Math.sin(angTack * 14.0 + distTack * 4.5) * Math.exp(-distTack * 2.6);

      const dxClew = 1.0 - u, dyClew = 1.0 - v;
      const distClew = Math.hypot(dxClew, dyClew);
      const angClew = Math.atan2(dyClew, dxClew + 0.005);
      const foldClew = Math.sin(angClew * 12.0 + distClew * 4.0) * Math.exp(-distClew * 2.9);

      const dxHead = u, dyHead = v;
      const distHead = Math.hypot(dxHead, dyHead);
      const angHead = Math.atan2(dyHead, dxHead + 0.005);
      const foldHead = Math.sin(angHead * 10.0) * Math.exp(-distHead * 3.4);

      const folds = foldTack * 16.0 + foldClew * 14.0 + foldHead * 10.0;

      // Subtle warm natural cotton/Dacron weave albedo variation
      const aBase = 244 + panelShift + weave * 5.2 - ripstop * 5.0 + speck * 8.0 + (slubRow - 0.5) * 4.5 + folds * 0.35;
      ad[idx]     = Math.max(205, Math.min(255, aBase));
      ad[idx + 1] = Math.max(203, Math.min(255, aBase - 1.5));
      ad[idx + 2] = Math.max(198, Math.min(255, aBase - 4.0));
      ad[idx + 3] = 255;

      // TRUE matte woven fabric roughness: 204..248 (0.80..0.97) — ZERO plastic glare!
      const rVal = Math.max(198, Math.min(250, 224 + weave * 12.0 + speck * 14.0 - ripstop * 8.0 + panelShift * 1.4));
      rd[idx] = rd[idx + 1] = rd[idx + 2] = rVal;
      rd[idx + 3] = 255;

      // Backlit single-layer cloth translucency (warmest in open belly, subtly attenuated at edges)
      const bellyGlow = 0.55 + 0.45 * Math.sin(u * Math.PI) * Math.sin(v * Math.PI);
      const tVal = Math.max(80, Math.min(255, (185 + bellyGlow * 55) + weave * 14.0 - ripstop * 22.0 + speck * 10.0));
      td[idx] = td[idx + 1] = td[idx + 2] = tVal;
      td[idx + 3] = 255;

      // Physical surface height for Sobel tangent-space Normal Map
      const hVal = Math.max(0, Math.min(255, 128 + weave * 20.0 + ripstop * 14.0 + folds * 1.65 + speck * 11.0 + (slubRow - 0.5) * 6.0));
      hd[idx] = hd[idx + 1] = hd[idx + 2] = hVal;
      hd[idx + 3] = 255;
    }
  }
  actx.putImageData(aImg, 0, 0);
  rctx.putImageData(rImg, 0, 0);
  tctx.putImageData(tImg, 0, 0);
  hctx.putImageData(hImg, 0, 0);

  // 2. Overlapped Cross-Cut Sailcloth Panel Seams + Double-Needle Zig-Zag Stitching
  for (let p = 1; p < panelCount; p++) {
    const y = (p / panelCount) * size;
    const drop = 24;

    const strokeCurve = (ctx, yOff = 0) => {
      ctx.beginPath();
      ctx.moveTo(0, y + yOff);
      ctx.quadraticCurveTo(size * 0.5, y + drop + yOff, size, y - 10 + yOff);
      ctx.stroke();
    };

    // Double-layer overlap tape band (subtle darker shadow on albedo + blocks 45% backlight!)
    actx.strokeStyle = 'rgba(128, 134, 126, 0.24)';
    actx.lineWidth = 10;
    strokeCurve(actx, 0);

    // Subtle shadowed edge of overlapped cloth fold
    actx.strokeStyle = 'rgba(92, 98, 92, 0.34)';
    actx.lineWidth = 1.6;
    strokeCurve(actx, 5);

    // Crisp double-needle stitched seam lines (dashed micro-stitches!)
    actx.save();
    actx.setLineDash([5, 4]);
    actx.strokeStyle = 'rgba(84, 90, 86, 0.42)';
    actx.lineWidth = 1.4;
    strokeCurve(actx, -2.5);
    strokeCurve(actx, 2.5);
    actx.restore();

    // Physical overlapped step in height map (normal map renders crisp real seam lip!)
    hctx.strokeStyle = 'rgba(176, 176, 176, 0.78)';
    hctx.lineWidth = 9;
    strokeCurve(hctx, 0);
    hctx.strokeStyle = 'rgba(72, 72, 72, 0.85)';
    hctx.lineWidth = 2.0;
    strokeCurve(hctx, 5);

    // Double-layer cloth blocks backlight strongly along seam tape!
    tctx.strokeStyle = 'rgba(72, 72, 72, 0.75)';
    tctx.lineWidth = 11;
    strokeCurve(tctx, 0);

    // Slightly smoother tape weave in roughness map
    rctx.strokeStyle = 'rgba(205, 205, 205, 0.7)';
    rctx.lineWidth = 10;
    strokeCurve(rctx, 0);
  }

  // 3. Tapered Structural Batten Pockets (4 on Mainsail, 2 on Jib)
  const battenVs = isMain ? [0.22, 0.42, 0.62, 0.80] : [0.35, 0.65];
  for (const bv of battenVs) {
    const y = (1.0 - bv) * size;
    const x0 = isMain ? size * 0.03 : size * 0.24;
    const x1 = size * 0.99;

    const strokeBatten = (ctx) => {
      ctx.beginPath();
      ctx.moveTo(x0, y + 10);
      ctx.quadraticCurveTo(size * 0.55, y - 9, x1, y + 4);
      ctx.stroke();
    };

    // Batten pocket cloth casing on albedo
    const bGrad = actx.createLinearGradient(x0, y, x1, y);
    bGrad.addColorStop(0, 'rgba(105, 114, 108, 0.16)');
    bGrad.addColorStop(0.45, 'rgba(88, 98, 92, 0.36)');
    bGrad.addColorStop(1, 'rgba(76, 86, 82, 0.46)');
    actx.strokeStyle = bGrad;
    actx.lineWidth = isMain ? 11 : 7.5;
    actx.lineCap = 'round';
    strokeBatten(actx);

    // Raised 3D tubular batten pocket ridge in height map
    hctx.strokeStyle = 'rgba(232, 232, 232, 0.92)';
    hctx.lineWidth = isMain ? 10 : 7;
    hctx.lineCap = 'round';
    strokeBatten(hctx);

    // Batten blocks backlight crisply -> unmistakable real backlit sail silhouette!
    tctx.strokeStyle = 'rgba(34, 34, 34, 0.88)';
    tctx.lineWidth = isMain ? 12 : 8;
    tctx.lineCap = 'round';
    strokeBatten(tctx);
  }

  // 4. Layered Radial Corner Reinforcement Patches + Metallic Cringle Grommets
  const drawReinforcedCorner = (cx, cy, r, withRing = true) => {
    for (const [rad, alpha, backDark] of [[r, 0.16, 0.42], [r * 0.68, 0.24, 0.62], [r * 0.40, 0.30, 0.78]]) {
      actx.fillStyle = `rgba(116, 124, 118, ${alpha})`;
      actx.beginPath();
      actx.arc(cx, cy, rad, 0, Math.PI * 2);
      actx.fill();

      actx.save();
      actx.setLineDash([4, 4]);
      actx.strokeStyle = 'rgba(82, 90, 84, 0.38)';
      actx.lineWidth = 1.4;
      actx.beginPath();
      actx.arc(cx, cy, rad, 0, Math.PI * 2);
      actx.stroke();
      actx.restore();

      hctx.strokeStyle = 'rgba(195, 195, 195, 0.65)';
      hctx.lineWidth = 3.0;
      hctx.beginPath();
      hctx.arc(cx, cy, rad, 0, Math.PI * 2);
      hctx.stroke();

      // Multi-layer corner patches block more backlight!
      tctx.fillStyle = `rgba(48, 48, 48, ${backDark})`;
      tctx.beginPath();
      tctx.arc(cx, cy, rad, 0, Math.PI * 2);
      tctx.fill();
    }

    if (withRing) {
      const rx = cx === 0 ? 22 : size - 22;
      const ry = cy === 0 ? 22 : size - 22;
      actx.strokeStyle = 'rgba(130, 112, 82, 0.85)';
      actx.lineWidth = 5;
      actx.beginPath();
      actx.arc(rx, ry, 10, 0, Math.PI * 2);
      actx.stroke();
    }
  };
  drawReinforcedCorner(0, size, 155, true);    // Tack
  drawReinforcedCorner(size, size, 145, true); // Clew
  drawReinforcedCorner(0, 0, 125, false);      // Head

  // 5. Convert Height Canvas -> TRUE Tangent-Space RGB Normal Map via Sobel Gradient
  const hData = hctx.getImageData(0, 0, size, size).data;
  const nImg = nctx.createImageData(size, size);
  const nd = nImg.data;
  const strength = 2.6;

  const sampleH = (x, y) => {
    const cx = Math.max(0, Math.min(size - 1, x));
    const cy = Math.max(0, Math.min(size - 1, y));
    return hData[(cy * size + cx) * 4] / 255.0;
  };

  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const tl = sampleH(x - 1, y - 1), tc = sampleH(x, y - 1), tr = sampleH(x + 1, y - 1);
      const ml = sampleH(x - 1, y),                             mr = sampleH(x + 1, y);
      const bl = sampleH(x - 1, y + 1), bc = sampleH(x, y + 1), br = sampleH(x + 1, y + 1);

      const dx = (tr + 2 * mr + br) - (tl + 2 * ml + bl);
      const dy = (bl + 2 * bc + br) - (tl + 2 * tc + tr);

      let nx = -dx * strength;
      let ny =  dy * strength;
      let nz = 1.0;
      const invLen = 1.0 / Math.hypot(nx, ny, nz);
      nx *= invLen; ny *= invLen; nz *= invLen;

      const idx = (y * size + x) * 4;
      nd[idx]     = Math.round((nx * 0.5 + 0.5) * 255);
      nd[idx + 1] = Math.round((ny * 0.5 + 0.5) * 255);
      nd[idx + 2] = Math.round((nz * 0.5 + 0.5) * 255);
      nd[idx + 3] = 255;
    }
  }
  nctx.putImageData(nImg, 0, 0);

  const makeTex = (c, isColor) => {
    const tex = new THREE.CanvasTexture(c);
    tex.anisotropy = 4;
    if (isColor) tex.colorSpace = THREE.SRGBColorSpace;
    tex.needsUpdate = true;
    return tex;
  };

  return {
    map: makeTex(albedoCanvas, true),
    normalMap: makeTex(normalCanvas, false),
    roughnessMap: makeTex(roughCanvas, false),
    backlitMap: makeTex(backlitCanvas, false),
  };
}

/**
 * Generates handcrafted planked warm-teak / smoked-walnut yacht deck PBR textures
 * (fine wood grain + dark caulking lines between deck planks!).
 */
function createTeakDeckTextures() {
  const w = 512, h = 256;
  const cMap = document.createElement('canvas');
  const cBump = document.createElement('canvas');
  cMap.width = cBump.width = w;
  cMap.height = cBump.height = h;

  const ctx = cMap.getContext('2d');
  const bctx = cBump.getContext('2d');

  ctx.fillStyle = '#9c7d5c';
  ctx.fillRect(0, 0, w, h);
  bctx.fillStyle = '#888888';
  bctx.fillRect(0, 0, w, h);

  // Subtle plank bands + organic wood fiber grain
  const planks = 12;
  const plankH = h / planks;
  for (let i = 0; i < planks; i++) {
    const y0 = i * plankH;
    const toneShift = (i % 3 - 1) * 9;
    ctx.fillStyle = `rgb(${156 + toneShift}, ${124 + toneShift * 0.8}, ${92 + toneShift * 0.6})`;
    ctx.fillRect(0, y0, w, plankH);

    // Fine longitudinal timber grain
    for (let s = 0; s < 5; s++) {
      ctx.strokeStyle = `rgba(82, 58, 38, ${0.08 + (s % 2) * 0.05})`;
      ctx.lineWidth = 1.0;
      ctx.beginPath();
      const gy = y0 + ((s + 0.5) / 5) * plankH;
      ctx.moveTo(0, gy);
      ctx.bezierCurveTo(w * 0.33, gy + 1.5, w * 0.66, gy - 1.5, w, gy);
      ctx.stroke();
    }

    // Crisp recessed dark marine caulking line between planks
    ctx.fillStyle = 'rgba(34, 26, 20, 0.72)';
    ctx.fillRect(0, y0, w, 1.8);
    bctx.fillStyle = '#383838';
    bctx.fillRect(0, y0, w, 2.2);
  }

  const map = new THREE.CanvasTexture(cMap);
  map.colorSpace = THREE.SRGBColorSpace;
  map.anisotropy = 4;
  const bumpMap = new THREE.CanvasTexture(cBump);
  bumpMap.anisotropy = 4;
  return { map, bumpMap };
}

/**
 * Builds a realistic doubly-curved sculpted yacht sail with true aerodynamic draft,
 * gentle luff-to-leech twist, subtle organic wind-ripple undulation, and clean edge thickness.
 */
function createSculptedSailGeometry({
  side = 1,
  baseY = 0.22,
  height = 1.40,
  maxWidth = 0.72,
  mastOffset = 0.026,
  camber = 0.22,
  thickness = 0.016,
  segsU = 42,
  segsV = 50,
}) {
  const positions = [];
  const uvs = [];
  const indices = [];

  const gridCols = segsU + 1;
  const gridRows = segsV + 1;
  const vertsPerFace = gridCols * gridRows;

  function samplePoint(u, v) {
    // Realistic curved yacht luff (jib rakes gracefully along the taut forestay!)
    const luffX = side > 0
      ? mastOffset - 0.008 * Math.sin(v * Math.PI)
      : -mastOffset - (1.0 - v) * 0.02 - 0.012 * Math.sin(v * Math.PI);

    // Realistic yacht sail roach (fuller aerodynamic upper curve on mainsail, crisp jib leech)
    const roach = side > 0
      ? Math.pow(Math.max(1.0 - v, 0.0001), 0.74) * (0.86 + 0.30 * Math.sin(v * Math.PI))
      : Math.pow(Math.max(1.0 - v, 0.0001), 0.86) * (0.94 + 0.14 * Math.sin(v * Math.PI));

    const widthAtV = maxWidth * roach;
    const x = side > 0
      ? luffX + u * widthAtV
      : luffX - u * widthAtV;

    // Realistic yacht foot curve (mainsail sits neatly above curved boom, jib sweeps down toward bow)
    const footCurve = side > 0
      ? 0.026 * Math.sin(u * Math.PI) * (1.0 - v)
      : (0.045 * Math.sin(u * Math.PI) - 0.052 * u) * (1.0 - v);
    const y = baseY + v * height + footCurve;

    // Aerodynamic 3D draft (maximum belly at 38% chord from luff — REAL airfoil camber!)
    const draftU = Math.sin(Math.pow(u, 0.76) * Math.PI);
    const draftV = Math.sin(Math.pow(v, 0.85) * Math.PI);
    // Natural windward twist at the upper leech
    const twist = Math.pow(v, 1.8) * 0.095 * u * side;
    // Ultra-subtle organic cloth undulation + real fabric corner tension folds!
    const softBillowRipple = Math.sin(v * Math.PI * 6.0) * 0.0055 * draftU * (1.0 - v * 0.45);
    const tackFold = Math.sin(Math.atan2(v, u + 0.02) * 10.0) * Math.exp(-Math.hypot(u, v) * 3.4) * 0.009;
    const clewFold = Math.sin(Math.atan2(v, 1.0 - u + 0.02) * 9.0) * Math.exp(-Math.hypot(1.0 - u, v) * 3.6) * 0.008;
    const zCenter = camber * draftU * draftV * (1.0 - 0.18 * v) + twist + softBillowRipple + tackFold + clewFold;

    // Authentic crisp woven sailcloth thickness (thin natural fabric, NOT thick glass!)
    const edgeDist = Math.min(u, 1.0 - u, v, 1.0 - v);
    const edgeFactor = Math.sqrt(Math.max(0.0, Math.min(1.0, edgeDist * 18.0)));
    const halfT = thickness * (0.20 + 0.80 * edgeFactor);

    return { x, y, zCenter, halfT };
  }

  for (let face = 0; face < 2; face++) {
    const sign = face === 0 ? 1 : -1;
    for (let iv = 0; iv <= segsV; iv++) {
      const v = iv / segsV;
      for (let iu = 0; iu <= segsU; iu++) {
        const u = iu / segsU;
        const p = samplePoint(u, v);
        positions.push(p.x, p.y, p.zCenter + sign * p.halfT);
        uvs.push(u, v);
      }
    }
  }

  for (let iv = 0; iv < segsV; iv++) {
    for (let iu = 0; iu < segsU; iu++) {
      const a = iv * gridCols + iu;
      const b = a + 1;
      const c = (iv + 1) * gridCols + iu;
      const d = c + 1;

      if (side > 0) {
        indices.push(a, b, d, a, d, c);
        const A = a + vertsPerFace, B = b + vertsPerFace, C = c + vertsPerFace, D = d + vertsPerFace;
        indices.push(A, D, B, A, C, D);
      } else {
        indices.push(a, d, b, a, c, d);
        const A = a + vertsPerFace, B = b + vertsPerFace, C = c + vertsPerFace, D = d + vertsPerFace;
        indices.push(A, B, D, A, D, C);
      }
    }
  }

  const stitchEdge = (ring) => {
    for (let i = 0; i < ring.length - 1; i++) {
      const f0 = ring[i], f1 = ring[i + 1];
      const b0 = f0 + vertsPerFace, b1 = f1 + vertsPerFace;
      indices.push(f0, b0, b1, f0, b1, f1);
    }
  };

  const bottomRing = [], topRing = [], leftRing = [], rightRing = [];
  for (let iu = 0; iu <= segsU; iu++) {
    bottomRing.push(iu);
    topRing.push(segsV * gridCols + (segsU - iu));
  }
  for (let iv = 0; iv <= segsV; iv++) {
    rightRing.push(iv * gridCols + segsU);
    leftRing.push((segsV - iv) * gridCols);
  }
  if (side > 0) {
    stitchEdge(bottomRing); stitchEdge(rightRing); stitchEdge(topRing); stitchEdge(leftRing);
  } else {
    stitchEdge([...bottomRing].reverse()); stitchEdge([...leftRing].reverse());
    stitchEdge([...topRing].reverse()); stitchEdge([...rightRing].reverse());
  }

  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  geo.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
  geo.setIndex(indices);
  geo.computeVertexNormals();
  return geo;
}

/**
 * Builds a sleek, realistic modern sailing-yacht hull + separate recessed teak deck inlay.
 */
function createRealisticYachtHull() {
  const segsX = 60;
  const segsR = 26;

  // Hull outer shell (below gunwale)
  const hullPos = [], hullUV = [], hullIdx = [];
  // Recessed planked teak deck surface (inside gunwale)
  const deckPos = [], deckUV = [], deckIdx = [];

  for (let ix = 0; ix <= segsX; ix++) {
    const t = ix / segsX; // 0 = sharp bow (left), 1 = sculpted transom stern (right)
    const x = -0.88 + t * 1.66;

    // Realistic yacht waterline & beam profile (pointed bow, fuller aft quarter, sleek stern)
    const bowFactor = Math.pow(Math.min(1.0, t / 0.55), 0.72);
    const sternFactor = Math.pow(Math.max(0.0, 1.0 - Math.max(0.0, (t - 0.45) / 0.55)), 0.52);
    const beam = 0.215 * Math.min(bowFactor, Math.max(0.32 * Math.sin(t * Math.PI), sternFactor)) * Math.sin(Math.pow(t, 0.75) * Math.PI);

    // Classic modern yacht sheer line: refined upward sweep at bow, low poised amidships
    const sheerY = 0.098 + 0.072 * Math.pow(1.0 - t, 2.8) + 0.018 * Math.pow(t, 2.0);
    // Deep-V graceful bow entry sweeping down smoothly under waterline
    const arch = Math.sin(Math.pow(t, 0.85) * Math.PI);
    const hullDepth = 0.115 * Math.pow(arch, 0.65);

    // 1. Hull cross-section from port gunwale -> keel -> starboard gunwale
    for (let ir = 0; ir <= segsR; ir++) {
      const s = (ir / segsR) * 2.0 - 1.0; // -1 (port gunwale) -> 0 (keel) -> +1 (starboard gunwale)
      const absS = Math.abs(s);
      // Slight yacht flare near bow, rounded chine amidships
      const flare = Math.pow(absS, 0.68);
      const z = Math.sign(s) * beam * flare;
      const y = sheerY - hullDepth * Math.pow(1.0 - absS * absS, 0.72);
      hullPos.push(x, y, z);
      hullUV.push(t, ir / segsR);
    }

    // 2. Recessed teak deck strip across beam
    const deckCols = 10;
    for (let ic = 0; ic <= deckCols; ic++) {
      const s = (ic / deckCols) * 2.0 - 1.0; // -1..+1
      const z = s * beam * 0.94;
      // Subtle classic cambered yacht deck crown
      const crown = (1.0 - s * s) * 0.016 * Math.sin(t * Math.PI);
      const y = sheerY - 0.004 + crown;
      deckPos.push(x, y, z);
      deckUV.push(t, ic / deckCols);
    }
  }

  const hStride = segsR + 1;
  for (let ix = 0; ix < segsX; ix++) {
    for (let ir = 0; ir < segsR; ir++) {
      const a = ix * hStride + ir;
      const b = a + 1;
      const c = (ix + 1) * hStride + ir;
      const d = c + 1;
      hullIdx.push(a, c, d, a, d, b);
    }
  }

  const dStride = 11;
  for (let ix = 0; ix < segsX; ix++) {
    for (let ic = 0; ic < 10; ic++) {
      const a = ix * dStride + ic;
      const b = a + 1;
      const c = (ix + 1) * dStride + ic;
      const d = c + 1;
      deckIdx.push(a, b, d, a, d, c);
    }
  }

  const hullGeo = new THREE.BufferGeometry();
  hullGeo.setAttribute('position', new THREE.Float32BufferAttribute(hullPos, 3));
  hullGeo.setAttribute('uv', new THREE.Float32BufferAttribute(hullUV, 2));
  hullGeo.setIndex(hullIdx);
  hullGeo.computeVertexNormals();

  const deckGeo = new THREE.BufferGeometry();
  deckGeo.setAttribute('position', new THREE.Float32BufferAttribute(deckPos, 3));
  deckGeo.setAttribute('uv', new THREE.Float32BufferAttribute(deckUV, 2));
  deckGeo.setIndex(deckIdx);
  deckGeo.computeVertexNormals();

  return { hullGeo, deckGeo };
}

/**
 * Helper to create a razor-fine tensioned 3D wire / shroud between two 3D points.
 */
function createWireMesh(p1, p2, radius, mat) {
  const dir = new THREE.Vector3().subVectors(p2, p1);
  const len = dir.length();
  const geo = new THREE.CylinderGeometry(radius, radius, len, 8);
  const mesh = new THREE.Mesh(geo, mat);
  mesh.position.copy(p1).add(p2).multiplyScalar(0.5);
  mesh.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), dir.normalize());
  return mesh;
}

/**
 * Generates Studio Softbox + Black Negative-Fill HDRI Environment Maps.
 */
function buildStudioEnvironment(renderer, isDark) {
  const pmrem = new THREE.PMREMGenerator(renderer);
  pmrem.compileEquirectangularShader();

  const envScene = new THREE.Scene();
  const domeMat = new THREE.MeshBasicMaterial({
    color: isDark ? new THREE.Color(0x050707) : new THREE.Color(0xe8e7df),
    side: THREE.BackSide,
  });
  envScene.add(new THREE.Mesh(new THREE.SphereGeometry(18, 24, 16), domeMat));

  const addPanel = (w, h, colorHex, intensity, pos, lookAt) => {
    const mat = new THREE.MeshBasicMaterial({
      color: new THREE.Color(colorHex).multiplyScalar(intensity),
      side: THREE.DoubleSide,
    });
    const mesh = new THREE.Mesh(new THREE.PlaneGeometry(w, h), mat);
    mesh.position.set(...pos);
    mesh.lookAt(...lookAt);
    envScene.add(mesh);
  };

  if (isDark) {
    // Low-key Twilight/Opal Studio Lighting:
    addPanel(4.4, 11.5, 0xd8f3ea, 5.0, [-5.4, 5.8, 4.0], [0, 0.8, 0]);   // crisp celadon-white key softbox
    addPanel(2.8, 9.8, 0xffeed0, 3.6, [6.0, 3.8, 1.8], [0, 0.8, 0]);     // warm edge rim strip
    addPanel(5.8, 5.8, 0xf2c26e, 2.4, [0.4, 2.4, -6.2], [0, 0.8, 0]);    // warm golden backlight through sails
    addPanel(8.0, 3.0, 0x86bfb0, 1.3, [0, 9.5, 1.5], [0, 0.5, 0]);       // zenith fill
    addPanel(7.0, 7.0, 0x010202, 1.0, [4.6, 0.4, 5.4], [0, 0.6, 0]);     // front-right negative fill flag
  } else {
    // Sunlit Museum Gallery Lighting with Black Negative-Fill Flags:
    addPanel(6.5, 10.5, 0xffffff, 4.0, [-5.2, 6.2, 4.4], [0, 0.8, 0]);   // sunlit window softbox
    addPanel(5.2, 6.2, 0xfff1d2, 2.4, [5.4, 3.6, -3.0], [0, 0.8, 0]);    // warm sunlit backlight
    addPanel(3.4, 11.0, 0x16201e, 1.0, [-6.4, 1.8, -1.8], [0, 0.8, 0]);  // left negative-fill flag
    addPanel(3.8, 11.0, 0x1a201e, 1.0, [6.2, 1.4, 2.6], [0, 0.8, 0]);    // right negative-fill flag
    addPanel(12.0, 3.2, 0x26322f, 1.0, [0, -5.5, 2.0], [0, 0.5, 0]);     // lower horizon bounce
  }

  const rt = pmrem.fromScene(envScene, 0.025);
  pmrem.dispose();
  return rt.texture;
}

/**
 * Mirror Still Water with Subtle Capillary Micro-Ripples, Organic Caustics & Word-Infused Gold Ripple
 */
function createMirrorWaterMaterial(reflTexture) {
  return new THREE.ShaderMaterial({
    transparent: true,
    depthWrite: false,
    uniforms: {
      uReflMap: { value: reflTexture },
      uRes: { value: new THREE.Vector2(780, 496) },
      uTime: { value: 0 },
      uDark: { value: 0 },
      uListen: { value: 0 },
      uThink: { value: 0 },
      uVoice: { value: 0 },
      uDropAge: { value: -1 },
      uImpactPos: { value: new THREE.Vector2(0.56, 0.08) },
    },
    vertexShader: `
      varying vec3 vWorldPos;
      void main() {
        vec4 wp = modelMatrix * vec4(position, 1.0);
        vWorldPos = wp.xyz;
        gl_Position = projectionMatrix * viewMatrix * wp;
      }
    `,
    fragmentShader: `
      precision highp float;
      uniform sampler2D uReflMap;
      uniform vec2  uRes;
      uniform float uTime;
      uniform float uDark;
      uniform float uListen;
      uniform float uThink;
      uniform float uVoice;
      uniform float uDropAge;
      uniform vec2  uImpactPos;

      varying vec3 vWorldPos;
      const float PI = 3.14159265;

      float causticWeb(vec2 uv, float t) {
        float a = sin(uv.x * 3.9 + t * 0.52 + sin(uv.y * 3.2 - t * 0.40));
        float b = cos(uv.y * 4.3 - t * 0.46 + cos(uv.x * 3.6 + t * 0.48));
        float c = sin((uv.x - uv.y) * 3.0 + t * 0.32);
        float v = 0.5 + 0.5 * (a * b * 0.65 + c * 0.35);
        return pow(clamp(v, 0.0, 1.0), 3.6);
      }

      void main() {
        vec2 reflUV = gl_FragCoord.xy / uRes;

        // Smooth radial pool fade into exact page background
        float distCenter = length(vec2(vWorldPos.x * 0.64, vWorldPos.z * 0.58));
        float poolAlpha = 1.0 - smoothstep(0.28, 1.32, distCenter);
        if (poolAlpha <= 0.002) discard;

        // Real calm-harbor capillary micro-ripples (smooth multi-angle swell)
        float swell1 = sin(vWorldPos.z * 8.2 - uTime * 1.05 + vWorldPos.x * 2.4);
        float swell2 = sin(vWorldPos.x * 6.5 + vWorldPos.z * 4.8 + uTime * 0.78);
        float calmDisp = (swell1 * 0.65 + swell2 * 0.35) * 0.0024 * clamp(vWorldPos.z * 0.45 + 0.32, 0.0, 1.0);

        // Listening fluid ripple
        float rCenter = length(vWorldPos.xz);
        float voiceWave = uListen * uVoice * sin(rCenter * 11.0 - uTime * 3.6) * exp(-rCenter * 1.05) * 0.009;

        // Word Infused pale-gold bioluminescent ripple expanding cleanly from drop impact
        float dropRing = 0.0;
        float dropDisp = 0.0;
        if (uDropAge > 0.20) {
          float p = clamp((uDropAge - 0.20) / 0.80, 0.0, 1.0);
          float ease = 1.0 - pow(1.0 - p, 2.2);
          float dImp = length(vWorldPos.xz - uImpactPos);
          float rad1 = 0.06 + ease * 1.48;
          float rad2 = max(0.0, rad1 - 0.18);
          float ring1 = exp(-pow((dImp - rad1) * 18.0, 2.0));
          float ring2 = exp(-pow((dImp - rad2) * 14.0, 2.0)) * 0.45;
          float fade = sin(p * PI) * (1.0 - p * 0.42);
          dropRing = (ring1 + ring2) * fade;
          dropDisp = ring1 * 0.009 * fade;
        }

        // 3-tap soft mirror reflection lookup
        float dx = calmDisp + voiceWave + dropDisp;
        float blur = 0.0020 + smoothstep(0.0, 2.1, max(vWorldPos.z, 0.0)) * 0.0055;
        vec3 r0 = texture2D(uReflMap, reflUV + vec2(dx, 0.0)).rgb;
        vec3 r1 = texture2D(uReflMap, reflUV + vec2(dx + blur, blur * 0.45)).rgb;
        vec3 r2 = texture2D(uReflMap, reflUV + vec2(dx - blur, -blur * 0.45)).rgb;
        vec3 reflCol = (r0 * 0.5 + r1 * 0.25 + r2 * 0.25);

        vec3 bgCol = mix(vec3(0.953, 0.953, 0.933), vec3(0.039, 0.043, 0.039), uDark);
        vec3 baseWater = mix(vec3(0.935, 0.946, 0.938), vec3(0.020, 0.029, 0.028), uDark);

        // Soft organic water caustics & subtle capillary highlight glints
        float caust = causticWeb(vWorldPos.xz * 1.25, uTime * 0.68) * 0.65
                    + causticWeb(vWorldPos.xz * 1.85 + 2.4, -uTime * 0.52) * 0.45;
        float underHull = exp(-dot(vWorldPos.xz * vec2(0.84, 1.15), vWorldPos.xz * vec2(0.84, 1.15)));
        vec3 caustCol = mix(
          mix(vec3(0.46, 0.74, 0.68), vec3(0.92, 0.76, 0.42), 0.28 + uThink * 0.45),
          mix(vec3(0.42, 0.80, 0.70), vec3(0.98, 0.82, 0.48), 0.36 + uThink * 0.48),
          uDark
        );

        // Contact waterline ambient occlusion right along the hull belly (grounds the yacht realistically!)
        float hullAO = exp(-pow(vWorldPos.x / 0.78, 2.0) * 1.2 - pow(vWorldPos.z / 0.19, 2.0) * 2.4);

        float reflStrength = mix(0.44, 0.64, uDark) * (1.0 - smoothstep(0.12, 1.20, distCenter));
        vec3 col = mix(baseWater, reflCol, reflStrength);
        // Subtle hull contact shadow grounding boat into water
        col *= 1.0 - hullAO * mix(0.08, 0.28, uDark);
        col += caustCol * caust * underHull * mix(0.11, 0.28, uDark) * (1.0 + uVoice * 0.35);

        // Listening soft ring
        if (uListen * uVoice > 0.02) {
          float wProg = fract(uTime * 0.34);
          float wRad = 0.28 + wProg * 1.35;
          float voiceRingGlow = exp(-pow((rCenter - wRad) * 14.0, 2.0)) * sin(wProg * PI) * uVoice;
          vec3 lCol = mix(vec3(0.85, 0.34, 0.24), vec3(0.92, 0.46, 0.34), uDark);
          col += lCol * voiceRingGlow * mix(0.14, 0.22, uDark);
        }

        // Pale-gold bioluminescent ripple on Word Infused
        if (dropRing > 0.001) {
          vec3 gCol = mix(vec3(0.84, 0.64, 0.22), vec3(1.0, 0.88, 0.56), uDark);
          col += gCol * dropRing * mix(0.56, 0.85, uDark);
        }

        col = mix(bgCol, col, poolAlpha);
        gl_FragColor = vec4(col, poolAlpha);
      }
    `,
  });
}

/**
 * Fast deterministic 2D value noise & ridged fractal noise for realistic fractured basalt rocks.
 */
function rockHash2D(ix, iy) {
  const n = Math.sin(ix * 127.1 + iy * 311.7) * 43758.5453123;
  return n - Math.floor(n);
}

function rockSmoothNoise(x, y) {
  const ix = Math.floor(x);
  const iy = Math.floor(y);
  const fx = x - ix;
  const fy = y - iy;
  const ux = fx * fx * (3.0 - 2.0 * fx);
  const uy = fy * fy * (3.0 - 2.0 * fy);
  const a = rockHash2D(ix, iy);
  const b = rockHash2D(ix + 1, iy);
  const c = rockHash2D(ix, iy + 1);
  const d = rockHash2D(ix + 1, iy + 1);
  return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy;
}

function rockRidgedFBM(x, y, octaves = 5) {
  let sum = 0.0;
  let amp = 0.52;
  let freq = 1.0;
  let weight = 1.0;
  for (let o = 0; o < octaves; o++) {
    const n = rockSmoothNoise(x * freq, y * freq);
    let ridge = 1.0 - Math.abs(n * 2.0 - 1.0);
    ridge = ridge * ridge * weight;
    weight = Math.min(1.0, Math.max(0.25, ridge * 1.8));
    sum += ridge * amp;
    // Rotate domain slightly each octave to break axis alignment
    const nx = x * 0.80 - y * 0.60;
    const ny = x * 0.60 + y * 0.80;
    x = nx;
    y = ny;
    freq *= 2.08;
    amp *= 0.50;
  }
  return sum;
}

/**
 * Builds sculptural 3D midground volcanic basalt coastal cliffs (Opal 3-layer spatial framing).
 * - Uses ridged fractal displacement so silhouettes have CRAGGY jagged rock terraces (not smooth sine blobs)
 * - Tapers ALL THE WAY below the waterline (y = -0.18) at the inner harbor tip -> ZERO vertical slab cut!
 * - High vertex density (64 x 44) captures crisp rocky silhouettes that occlude the L->R drifting stars.
 */
function createHarborHeadlandGeometry({
  side = -1,
  width = 2.6,
  height = 2.15,
  depth = 1.25,
  seed = 1.0,
  steepness = 1.15,
}) {
  const segsX = 64;
  const segsY = 44;
  const geo = new THREE.PlaneGeometry(width, height, segsX, segsY);
  const pos = geo.attributes.position;
  const uvAttr = geo.attributes.uv;

  for (let i = 0; i < pos.count; i++) {
    const px = pos.getX(i); // -width/2 .. +width/2
    const py = pos.getY(i); // -height/2 .. +height/2

    // u = 0 at outer screen edge, u = 1 at inner harbor-mouth rocky toe (strictly clamped to [0, 1] to prevent Math.pow NaN!)
    const u = THREE.MathUtils.clamp(
      side < 0 ? (px + width * 0.5) / width : (width * 0.5 - px) / width,
      0.0,
      1.0
    );
    // v = 0 at submerged base, v = 1 at jagged top cliff crest
    const v = THREE.MathUtils.clamp((py + height * 0.5) / height, 0.0, 1.0);

    // Dramatic Opal-style stepped cliff profile: tall craggy canyon wall near outer edge,
    // stepping down across jagged basalt ledges smoothly ALL THE WAY to zero at u = 1!
    const outerWall = Math.pow(Math.max(0.0, 1.0 - Math.pow(u, steepness)), 1.35);
    const terraceStep = Math.sin(u * 7.2 + seed * 2.1) * 0.08 * (1.0 - u) * Math.sin(u * Math.PI);
    const jagCrest = (rockRidgedFBM(u * 5.2 + seed * 3.7, seed * 1.9, 4) - 0.42) * 0.34 * (1.0 - u * 0.72);

    // Smooth taper to 0 at u -> 1 so the inner rocky toe plunges cleanly beneath the sea (ZERO blunt vertical wall!)
    const toeFade = 1.0 - THREE.MathUtils.smoothstep(u, 0.78, 1.0);
    const ridgeHeight = Math.max(0.0, (outerWall + terraceStep + jagCrest) * toeFade);

    // Base dips slightly below y = 0 (-0.18) so cliff anchors naturally into the water & sea mist
    const baseY = -0.18;
    const sculptedY = baseY + v * (ridgeHeight * height + 0.18);

    // Jagged lateral cliff overhang (Opal's vertical rock wall silhouette has organic stone notches!)
    const notchX =
      (rockRidgedFBM(u * 4.5 + seed * 2.3, v * 5.8 + seed * 4.1, 4) - 0.45) *
      0.20 *
      Math.sin(v * Math.PI) *
      (1.0 - u * 0.45) *
      (-side);

    // Deep fractured 3D basalt crag relief facing the central harbor light
    const cragLarge = rockRidgedFBM(px * 1.55 + seed * 5.0, sculptedY * 1.75 + seed * 2.0, 4);
    const cragFine = rockSmoothNoise(px * 5.4 + seed * 9.0, sculptedY * 6.2 - seed * 3.0);
    const relief = ((cragLarge - 0.45) * 0.46 + (cragFine - 0.5) * 0.14) * (0.2 + 0.8 * v) * toeFade;

    // Curve outer canyon wall forward toward camera for true theatrical framing depth
    const coveCurve = Math.pow(Math.max(0.0, 1.0 - u), 1.65) * depth * 0.68;

    pos.setXYZ(i, px + notchX, sculptedY, coveCurve + relief);
    // World-proportioned UVs so rock grain stays crisp and unstretched across the entire cliff face!
    uvAttr.setXY(i, (px + width * 0.5) * 0.75 + seed * 0.37, Math.max(0.0, sculptedY + 0.2) * 0.75);
  }

  geo.computeVertexNormals();
  return geo;
}

/**
 * Generates razor-crisp 512x512 procedural Volcanic Basalt PBR texture set:
 * - map (crevice ambient occlusion + mineral ridge variation, ZERO blurry camo blobs!)
 * - normalMap (high-frequency Sobel tangent-space fractured stone ridges & granular grit)
 * - roughnessMap (matte stone dust + tiny quartz/mica grazing glints)
 */
function createVolcanicRockPBRTextures() {
  const size = 512;
  const hBuf = new Float32Array(size * size);

  // Tileable period helper so wrapS/wrapT repeats seamlessly without seams
  const tileNoise = (x, y, period) => {
    const xi = Math.floor(x);
    const yi = Math.floor(y);
    const fx = x - xi;
    const fy = y - yi;
    const ux = fx * fx * (3.0 - 2.0 * fx);
    const uy = fy * fy * (3.0 - 2.0 * fy);
    const x0 = ((xi % period) + period) % period;
    const y0 = ((yi % period) + period) % period;
    const x1 = (x0 + 1) % period;
    const y1 = (y0 + 1) % period;
    const a = rockHash2D(x0, y0);
    const b = rockHash2D(x1, y0);
    const c = rockHash2D(x0, y1);
    const d = rockHash2D(x1, y1);
    return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy;
  };

  for (let y = 0; y < size; y++) {
    const ny = y / size;
    for (let x = 0; x < size; x++) {
      const nx = x / size;

      // 5 octaves of crisp ridged volcanic stone fractures + sharp fine granite grit
      const o1 = 1.0 - Math.abs(tileNoise(nx * 6, ny * 6, 6) * 2.0 - 1.0);
      const o2 = 1.0 - Math.abs(tileNoise(nx * 14 + o1 * 1.4, ny * 14 - o1 * 0.9, 14) * 2.0 - 1.0);
      const o3 = 1.0 - Math.abs(tileNoise(nx * 30, ny * 30, 30) * 2.0 - 1.0);
      const o4 = tileNoise(nx * 64, ny * 64, 64);
      const o5 = tileNoise(nx * 128, ny * 128, 128);
      // 1px photographic mineral grit (this gives Opal's basalt rocks their hyper-tactile edge sparkle!)
      const microGrit = rockHash2D(x * 1.7 + 13.0, y * 1.7 + 7.0);

      // Horizontal sedimentary/volcanic cleavage strata
      const strata = 1.0 - Math.abs(tileNoise(nx * 8, ny * 26 + o1 * 2.2, 26) * 2.0 - 1.0);

      const h =
        Math.pow(o1, 1.5) * 0.30 +
        Math.pow(o2, 1.7) * 0.26 +
        Math.pow(o3, 1.8) * 0.17 +
        strata * strata * 0.11 +
        o4 * 0.08 +
        o5 * 0.05 +
        microGrit * 0.06;

      hBuf[y * size + x] = Math.min(1.0, Math.max(0.0, h));
    }
  }

  // 1. Albedo / Crevice AO Canvas
  const mapC = document.createElement('canvas');
  mapC.width = mapC.height = size;
  const mapCtx = mapC.getContext('2d');
  const mapImg = mapCtx.createImageData(size, size);

  // 2. Roughness Canvas
  const roughC = document.createElement('canvas');
  roughC.width = roughC.height = size;
  const roughCtx = roughC.getContext('2d');
  const roughImg = roughCtx.createImageData(size, size);

  // 3. High-Strength Sobel Tangent-Space Normal Map Canvas
  const normC = document.createElement('canvas');
  normC.width = normC.height = size;
  const normCtx = normC.getContext('2d');
  const normImg = normCtx.createImageData(size, size);

  const sampleH = (x, y) => {
    const sx = ((x % size) + size) % size;
    const sy = ((y % size) + size) % size;
    return hBuf[sy * size + sx];
  };

  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const idx = (y * size + x) * 4;
      const h = hBuf[y * size + x];

      // Crevice AO: deep black fissures vs cool mineral-lit ridges
      const ao = Math.pow(Math.min(1.0, Math.max(0.0, (h - 0.14) / 0.72)), 1.35);
      const speck = rockHash2D(x * 3.1, y * 3.1) > 0.91 ? 26 : 0;
      const baseLum = 44 + ao * 176 + speck * ao;
      mapImg.data[idx] = Math.min(255, Math.round(baseLum * 0.94));
      mapImg.data[idx + 1] = Math.min(255, Math.round(baseLum * 1.0));
      mapImg.data[idx + 2] = Math.min(255, Math.round(baseLum * 0.96));
      mapImg.data[idx + 3] = 255;

      // Matte volcanic dust in crevices (248), slightly crisper crystalline ridges (170)
      const rVal = Math.round(248 - ao * 76 - speck * 1.1);
      roughImg.data[idx] = roughImg.data[idx + 1] = roughImg.data[idx + 2] = Math.max(130, Math.min(252, rVal));
      roughImg.data[idx + 3] = 255;

      // Sobel tangent-space normal
      const tl = sampleH(x - 1, y - 1);
      const tc = sampleH(x, y - 1);
      const tr = sampleH(x + 1, y - 1);
      const ml = sampleH(x - 1, y);
      const mr = sampleH(x + 1, y);
      const bl = sampleH(x - 1, y + 1);
      const bc = sampleH(x, y + 1);
      const br = sampleH(x + 1, y + 1);

      const dx = (tr + 2 * mr + br) - (tl + 2 * ml + bl);
      const dy = (bl + 2 * bc + br) - (tl + 2 * tc + tr);
      const strength = 5.4;
      let nx = -dx * strength;
      let ny = dy * strength;
      let nz = 1.0;
      const inv = 1.0 / Math.sqrt(nx * nx + ny * ny + nz * nz);
      nx *= inv;
      ny *= inv;
      nz *= inv;

      normImg.data[idx] = Math.round((nx * 0.5 + 0.5) * 255);
      normImg.data[idx + 1] = Math.round((ny * 0.5 + 0.5) * 255);
      normImg.data[idx + 2] = Math.round((nz * 0.5 + 0.5) * 255);
      normImg.data[idx + 3] = 255;
    }
  }

  mapCtx.putImageData(mapImg, 0, 0);
  roughCtx.putImageData(roughImg, 0, 0);
  normCtx.putImageData(normImg, 0, 0);

  const setup = (canvas, isColor) => {
    const tex = new THREE.CanvasTexture(canvas);
    tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
    tex.repeat.set(2.2, 2.2);
    tex.anisotropy = 4;
    if (isColor) tex.colorSpace = THREE.SRGBColorSpace;
    return tex;
  };

  return {
    map: setup(mapC, true),
    roughnessMap: setup(roughC, false),
    normalMap: setup(normC, false),
  };
}

/**
 * Soft Horizon Sea-Mist Veil tucked between the midground cliffs and the hero boat
 * Eliminates any razor-hard horizontal waterline seam where cliffs dip into the sea!
 */
function createHorizonMistVeil() {
  const mat = new THREE.ShaderMaterial({
    transparent: true,
    depthWrite: false,
    uniforms: {
      uDark: { value: 0 },
    },
    vertexShader: `
      varying vec2 vUv;
      void main() {
        vUv = uv;
        gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
      }
    `,
    fragmentShader: `
      precision highp float;
      uniform float uDark;
      varying vec2 vUv;
      void main() {
        // Vertical band peaking right along y = 0 waterline, feathering softly up & down
        float band = exp(-pow((vUv.y - 0.34) * 4.2, 2.0));
        float sideFade = 1.0 - smoothstep(0.42, 0.50, abs(vUv.x - 0.5));
        vec3 darkCol = vec3(0.039, 0.045, 0.042);
        vec3 lightCol = vec3(0.953, 0.953, 0.933);
        vec3 col = mix(lightCol, darkCol, uDark);
        float alpha = band * sideFade * mix(0.82, 0.88, uDark);
        gl_FragColor = vec4(col, alpha);
      }
    `,
  });
  const mesh = new THREE.Mesh(new THREE.PlaneGeometry(8.5, 1.0), mat);
  mesh.position.set(0.0, 0.08, -1.35);
  mesh.renderOrder = 0;
  return mesh;
}

/**
 * Velvety Twilight Sea-Mist Sky Dome sitting BEHIND the midground cliffs & stars
 * (Dark: deep top black #050706 -> subtle Opal celadon-slate harbor mist #1B2823 behind boat
 *  Light: warm alabaster #F3F3EE -> ultra-whisper sunlit sea-mist behind boat)
 */
function createAtmosphereBackdrop() {
  const mat = new THREE.ShaderMaterial({
    transparent: true,
    depthWrite: false,
    uniforms: {
      uDark: { value: 0 },
      uThink: { value: 0 },
    },
    vertexShader: `
      varying vec2 vUv;
      void main() {
        vUv = uv;
        gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
      }
    `,
    fragmentShader: `
      precision highp float;
      uniform float uDark;
      uniform float uThink;
      varying vec2 vUv;
      void main() {
        // Centered gently behind the sailboat & harbor mouth, fading completely to 0 at edges
        vec2 c = (vUv - vec2(0.50, 0.30)) * vec2(1.45, 1.65);
        float radial = exp(-dot(c, c) * 2.6);
        float topFade = smoothstep(0.96, 0.62, vUv.y);
        float botFade = smoothstep(0.02, 0.18, vUv.y);
        float mask = radial * topFade * botFade;

        vec3 darkMist = mix(vec3(0.115, 0.168, 0.150), vec3(0.165, 0.145, 0.095), uThink * 0.45);
        vec3 lightMist = mix(vec3(0.865, 0.905, 0.892), vec3(0.945, 0.915, 0.840), uThink * 0.35);

        vec3 col = mix(lightMist, darkMist, uDark);
        float alpha = mask * mix(0.28, 0.78, uDark);
        gl_FragColor = vec4(col, alpha);
      }
    `,
  });
  const mesh = new THREE.Mesh(new THREE.PlaneGeometry(9.5, 4.4), mat);
  mesh.position.set(0.0, 1.32, -4.4);
  mesh.renderOrder = -2;
  return mesh;
}

/**
 * 3D Volumetric Suspended Warm-Gold Memory Stardust inside the translucent sails
 * Upgraded to razor-sharp micro-diamond pinpoints (ZERO blurry green bubbles!)
 */
function createInternalStardust(count = 26) {
  const random = stageRandom(73);
  const positions = new Float32Array(count * 3);
  const seeds = new Float32Array(count);

  for (let i = 0; i < count; i++) {
    const isMain = i < Math.round(count * 0.62);
    const v = 0.16 + random() * 0.66;
    const u = 0.14 + random() * 0.66;
    const maxW = isMain ? 0.64 : 0.46;
    const side = isMain ? 1 : -1;
    const wAtV = maxW * Math.pow(1.0 - v, 0.78) * (0.84 + 0.24 * Math.sin(v * Math.PI));
    const x = side * (0.06 + u * wAtV);
    const y = 0.30 + v * (isMain ? 1.22 : 0.96);
    // Seated cleanly just on the front/inside of the woven cloth without clumping
    const z = (isMain ? 0.21 : 0.16) * Math.sin(u * Math.PI) * Math.sin(v * Math.PI) + 0.014;

    positions[i * 3] = x;
    positions[i * 3 + 1] = y;
    positions[i * 3 + 2] = z;
    seeds[i] = random() * 100.0;
  }

  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.BufferAttribute(positions, 3));
  geo.setAttribute('aSeed', new THREE.BufferAttribute(seeds, 1));

  const mat = new THREE.ShaderMaterial({
    transparent: true,
    depthWrite: false,
    blending: THREE.AdditiveBlending,
    uniforms: {
      uTime: { value: 0 },
      uDark: { value: 0 },
      uThink: { value: 0 },
      uPixelRatio: { value: Math.min(window.devicePixelRatio || 1, 2) },
    },
    vertexShader: `
      attribute float aSeed;
      uniform float uTime;
      uniform float uThink;
      uniform float uPixelRatio;
      varying float vAlpha;
      void main() {
        vec3 pos = position;
        pos.y += sin(uTime * 0.36 + aSeed) * 0.016;
        pos.x += cos(uTime * 0.26 + aSeed * 1.3) * 0.010;
        // Gently breathe slightly inward during Thinking (never clumps into a blob!)
        pos.x *= mix(1.0, 0.84, uThink);

        vec4 mv = modelViewMatrix * vec4(pos, 1.0);
        gl_Position = projectionMatrix * mv;
        vAlpha = 0.18 + 0.82 * pow(0.5 + 0.5 * sin(uTime * (0.58 + fract(aSeed) * 0.65) + aSeed), 2.4);
        gl_PointSize = (2.6 + fract(aSeed * 3.1) * 2.2) * uPixelRatio * (4.6 / max(-mv.z, 1.0));
      }
    `,
    fragmentShader: `
      precision highp float;
      uniform float uDark;
      uniform float uThink;
      varying float vAlpha;
      void main() {
        vec2 d = abs(gl_PointCoord - 0.5) * 2.0; // 0..1
        // Crisp 4-point Opal micro-diamond sparkle (ZERO blurry circle!)
        float diamond = pow(d.x, 0.65) + pow(d.y, 0.65);
        float core = smoothstep(0.62, 0.06, diamond);
        float spike = exp(-d.x * 16.0) * exp(-d.y * 3.8) + exp(-d.y * 16.0) * exp(-d.x * 3.8);
        float shape = clamp(core + spike * 0.45, 0.0, 1.0);
        if (shape < 0.01) discard;
        vec3 col = mix(vec3(0.95, 0.80, 0.42), vec3(1.0, 0.92, 0.70), uDark);
        float strength = mix(0.24, 0.72, uDark) * (0.65 + uThink * 0.65);
        gl_FragColor = vec4(col, shape * vAlpha * strength);
      }
    `,
  });

  const pts = new THREE.Points(geo, mat);
  pts.renderOrder = 3;
  return pts;
}

/**
 * Opal-Exact Deep-Sky Crisp Micro-Diamond Starfield (Layer 3, behind midground cliffs!)
 * - Pixel-crisp 4-point micro-diamonds (NOT blurry circles!)
 * - 3 authentic magnitude tiers (bright pure-white 1st mag / silver 2nd mag / 1px dust)
 * - Natural constellation pairs & clustered spacing
 * - Smoothly drifts LEFT -> RIGHT behind the midground harbor headlands!
 */
function createDeepSkyStars() {
  const random = stageRandom(129);
  const pts = [];
  const seeds = [];
  const tiers = []; // 2.0 = 1st-mag bright white diamond, 1.0 = 2nd-mag silver diamond, 0.0 = 3rd-mag 1px cosmic dust

  const spanX = 6.2; // wraps seamlessly from -3.1 -> +3.1 behind the cliffs
  const pushStar = (x, y, tier, seedOffset = 0) => {
    pts.push(x, y, -3.6 - random() * 0.6);
    tiers.push(tier);
    seeds.push(random() * 100.0 + seedOffset);
  };

  // 1. 1st-Magnitude Pure-White Crisp Micro-Diamond Stars (14 stars, including 4 Opal close binary pairs!)
  const firstMag = [
    [-1.65, 1.92], [-1.22, 1.62], [-0.84, 2.02], [-0.46, 1.76],
    [-0.12, 2.08], [0.34, 1.96],  [0.78, 1.74],  [1.18, 1.56],
    [1.58, 1.88],  [-1.42, 1.18], [-0.72, 1.32], [0.92, 1.24],
    [-2.08, 1.78], [2.02, 1.48],
  ];
  for (const [x, y] of firstMag) pushStar(x, y, 2.0);
  // Four delicate Opal-signature close binary pairs!
  pushStar(1.27, 1.54, 1.3);
  pushStar(-0.76, 2.05, 1.3);
  pushStar(0.42, 1.93, 1.2);
  pushStar(-1.14, 1.66, 1.2);

  // 2. 2nd-Magnitude Crisp Silver-White Micro-Diamonds (34 stars across the canyon sky)
  for (let i = 0; i < 34; i++) {
    const x = (random() - 0.5) * spanX;
    const y = 0.58 + Math.pow(random(), 0.78) * 1.68;
    pushStar(x, y, 1.0);
  }

  // 3. 3rd-Magnitude Far Cosmic Pinpoint Dust (58 ultra-fine 1px stars for deep sky richness)
  for (let i = 0; i < 58; i++) {
    const x = (random() - 0.5) * spanX;
    const y = 0.45 + random() * 1.85;
    pushStar(x, y, 0.0);
  }

  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.Float32BufferAttribute(pts, 3));
  geo.setAttribute('aSeed', new THREE.Float32BufferAttribute(seeds, 1));
  geo.setAttribute('aTier', new THREE.Float32BufferAttribute(tiers, 1));

  const mat = new THREE.ShaderMaterial({
    transparent: true,
    depthWrite: false,
    blending: THREE.AdditiveBlending,
    uniforms: {
      uTime: { value: 0 },
      uDark: { value: 0 },
      uPixelRatio: { value: Math.min(window.devicePixelRatio || 1, 2) },
    },
    vertexShader: `
      attribute float aSeed;
      attribute float aTier;
      uniform float uTime;
      uniform float uPixelRatio;
      varying float vAlpha;
      varying float vTier;
      varying float vEdgeFade;
      void main() {
        vec3 pos = position;
        // Authentic Opal LEFT -> RIGHT steady tranquil celestial drift with seamless wrap!
        float driftSpeed = 0.036 + aTier * 0.012;
        float span = 6.2;
        pos.x = mod(pos.x + uTime * driftSpeed + span * 0.5, span) - span * 0.5;
        // Imperceptible gentle vertical float
        pos.y += sin(uTime * 0.22 + aSeed) * 0.012;

        vec4 mv = modelViewMatrix * vec4(pos, 1.0);
        gl_Position = projectionMatrix * mv;

        // Calm asynchronous shimmer (never frantic strobing; 1st-mag stars stay crisply luminous!)
        float minFloor = aTier > 1.5 ? 0.68 : (aTier > 0.5 ? 0.42 : 0.22);
        float twinkle = minFloor + (1.0 - minFloor) * pow(0.5 + 0.5 * sin(uTime * (0.45 + fract(aSeed) * 0.55) + aSeed), 2.0);
        vAlpha = twinkle;
        vTier = aTier;

        // Smooth fade at outer horizontal wrap & near horizon waterline
        float xFade = 1.0 - smoothstep(2.15, 2.95, abs(pos.x));
        float yFade = smoothstep(0.35, 0.72, pos.y);
        vEdgeFade = xFade * yFade;

        // Sharp Opal pixel scale: 1st-mag 6.2px crisp diamond, 2nd-mag 3.9px, 3rd-mag 1.9px dust
        float baseSize = aTier > 1.5 ? 6.2 : (aTier > 0.5 ? 3.9 : 1.9);
        gl_PointSize = baseSize * uPixelRatio;
      }
    `,
    fragmentShader: `
      precision highp float;
      uniform float uDark;
      varying float vAlpha;
      varying float vTier;
      varying float vEdgeFade;
      void main() {
        vec2 d = abs(gl_PointCoord - 0.5) * 2.0; // 0..1 from center

        float shape;
        if (vTier > 0.5) {
          // Opal-exact RAZOR-CRISP 4-point micro-diamond / cross sparkle (zero muddy halo!)
          float astroid = pow(d.x, 0.58) + pow(d.y, 0.58);
          float sharpCore = smoothstep(0.68, 0.14, astroid);
          float axisCross = (exp(-d.x * 13.0) * exp(-d.y * 3.0) + exp(-d.y * 13.0) * exp(-d.x * 3.0)) * 0.65;
          shape = clamp(sharpCore + axisCross, 0.0, 1.0);
        } else {
          // Far 1px cosmic pinpoint dust
          float r = length(d);
          shape = smoothstep(0.85, 0.15, r);
        }

        if (shape < 0.015) discard;

        // 1st-mag pure crisp white, 2nd-mag cool silver-celadon, 3rd-mag pale mist
        vec3 darkCol = vTier > 1.5
          ? vec3(1.0, 1.0, 1.0)
          : (vTier > 0.5 ? vec3(0.88, 0.96, 0.93) : vec3(0.72, 0.82, 0.80));
        float darkIntensity = vTier > 1.5 ? 1.0 : (vTier > 0.5 ? 0.82 : 0.48);

        // In Light mode: keep extremely quiet subtle atmospheric dust (never fake night stars on daylight!)
        vec3 lightCol = vec3(0.42, 0.58, 0.54);
        float lightIntensity = vTier > 1.5 ? 0.12 : 0.05;

        vec3 col = mix(lightCol, darkCol, uDark);
        float inten = mix(lightIntensity, darkIntensity, uDark);
        gl_FragColor = vec4(col, shape * vAlpha * vEdgeFade * inten);
      }
    `,
  });

  const starPts = new THREE.Points(geo, mat);
  starPts.renderOrder = -1;
  return starPts;
}

/**
 * Mounts the Handcrafted 30%-Realistic 3D PBR Vela Sailboat & Mirror Still Water Engine.
 */
window.createVelaSailShader = function createVela3DStage(canvas) {
  let renderer;
  try {
    renderer = new THREE.WebGLRenderer({
      canvas,
      antialias: true,
      alpha: true,
      powerPreference: 'high-performance',
      preserveDrawingBuffer: true,
    });
  } catch (err) {
    console.error('[Vela3D] WebGL init failed:', err);
    return null;
  }

  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.08;
  renderer.outputColorSpace = THREE.SRGBColorSpace;

  const scene = new THREE.Scene();
  const bgLightColor = new THREE.Color(0xf3f3ee);
  const bgDarkColor = new THREE.Color(0x0a0b0a);
  const liveBgColor = new THREE.Color(0xf3f3ee);
  scene.background = liveBgColor;

  // Leica 85mm product-photography 3/4 marine hero angle
  const camera = new THREE.PerspectiveCamera(26, 390 / 248, 0.1, 30);
  const baseCamPos = new THREE.Vector3(0.66, 0.78, 4.75);
  camera.position.copy(baseCamPos);
  camera.lookAt(-0.02, 0.68, 0.0);

  const envLight = buildStudioEnvironment(renderer, false);
  const envDark = buildStudioEnvironment(renderer, true);
  scene.environment = envLight;

  const reflRT = new THREE.WebGLRenderTarget(512, 320, {
    minFilter: THREE.LinearFilter,
    magFilter: THREE.LinearFilter,
    format: THREE.RGBAFormat,
  });

  // ---- Physical Studio Lights ----
  const keyLight = new THREE.DirectionalLight(0xf8fffb, 2.3);
  keyLight.position.set(-2.8, 4.0, 3.2);
  scene.add(keyLight);

  const rimLight = new THREE.DirectionalLight(0xd8f2ea, 1.9);
  rimLight.position.set(2.8, 2.4, -2.8);
  scene.add(rimLight);

  // Warm backlit twilight/subsurface heart light shining THROUGH the stitched sailcloth & battens!
  const sssHeartLight = new THREE.PointLight(0xffcb72, 1.6, 3.4, 1.5);
  sssHeartLight.position.set(0.06, 0.74, -0.26);
  scene.add(sssHeartLight);

  // ---- Build Unified Handcrafted 3D Vessel ----
  const vesselGroup = new THREE.Group();
  scene.add(vesselGroup);

  // Procedural 30%-realistic PBR textures
  const mainTex = createSailPBRTextures({ isMain: true });
  const jibTex = createSailPBRTextures({ isMain: false });
  const deckTex = createTeakDeckTextures();

  // 1. Real Tactile Woven Celadon-Linen / Dacron Jib Sail (Left)
  //    TRUE matte fabric PBR: high roughness (0.80..0.94), ZERO clearcoat/glass shine,
  //    real tangent-space normalMap + velvet cloth sheen + backlit double-layer translucency!
  const jibGeo = createSculptedSailGeometry({
    side: -1,
    baseY: 0.22,
    height: 1.24,
    maxWidth: 0.62,
    mastOffset: 0.024,
    camber: 0.17,
    thickness: 0.008,
  });
  const jibMat = new THREE.MeshPhysicalMaterial({
    color: new THREE.Color(0x9dc9be),
    map: jibTex.map,
    normalMap: jibTex.normalMap,
    normalScale: new THREE.Vector2(1.25, 1.25),
    roughnessMap: jibTex.roughnessMap,
    roughness: 0.96,
    metalness: 0.0,
    ior: 1.15,
    specularIntensity: 0.14,
    clearcoat: 0.0,
    transmission: 0.0,
    emissive: new THREE.Color(0x63a694),
    emissiveMap: jibTex.backlitMap,
    emissiveIntensity: 0.14,
    envMapIntensity: 0.55,
    sheen: 0.88,
    sheenRoughness: 0.72,
    sheenColor: new THREE.Color(0xdcf4ec),
    side: THREE.DoubleSide,
  });
  const jibMesh = new THREE.Mesh(jibGeo, jibMat);
  vesselGroup.add(jibMesh);

  // 2. Real Tactile Woven Ecru-Linen / Dacron Main-Sail (Right, with 4 battens & stitched panels!)
  const mainGeo = createSculptedSailGeometry({
    side: 1,
    baseY: 0.22,
    height: 1.42,
    maxWidth: 0.72,
    mastOffset: 0.026,
    camber: 0.22,
    thickness: 0.009,
  });
  const mainMat = new THREE.MeshPhysicalMaterial({
    color: new THREE.Color(0xeeeae0),
    map: mainTex.map,
    normalMap: mainTex.normalMap,
    normalScale: new THREE.Vector2(1.30, 1.30),
    roughnessMap: mainTex.roughnessMap,
    roughness: 0.98,
    metalness: 0.0,
    ior: 1.14,
    specularIntensity: 0.12,
    clearcoat: 0.0,
    transmission: 0.0,
    emissive: new THREE.Color(0xe2c794),
    emissiveMap: mainTex.backlitMap,
    emissiveIntensity: 0.12,
    envMapIntensity: 0.52,
    sheen: 0.92,
    sheenRoughness: 0.76,
    sheenColor: new THREE.Color(0xfff6e6),
    side: THREE.DoubleSide,
  });
  const mainMesh = new THREE.Mesh(mainGeo, mainMat);
  vesselGroup.add(mainMesh);

  // 3. Sculpted Yacht Hull + Hand-Rubbed Planked Teak/Walnut Deck Inlay
  const { hullGeo, deckGeo } = createRealisticYachtHull();
  const hullMat = new THREE.MeshPhysicalMaterial({
    color: new THREE.Color(0xf0efe8),
    roughness: 0.24,
    metalness: 0.03,
    clearcoat: 0.42,
    clearcoatRoughness: 0.20,
    envMapIntensity: 1.25,
    side: THREE.DoubleSide,
  });
  const hullMesh = new THREE.Mesh(hullGeo, hullMat);
  vesselGroup.add(hullMesh);

  const deckMat = new THREE.MeshStandardMaterial({
    map: deckTex.map,
    bumpMap: deckTex.bumpMap,
    bumpScale: 0.008,
    roughness: 0.58,
    metalness: 0.04,
    color: new THREE.Color(0xcab292),
    side: THREE.DoubleSide,
  });
  const deckMesh = new THREE.Mesh(deckGeo, deckMat);
  vesselGroup.add(deckMesh);

  // 4. Precision Brushed-Titanium Mast, Curved Boom, Spreaders & Hairline Rigging Wires
  const mastMat = new THREE.MeshPhysicalMaterial({
    color: new THREE.Color(0xd2cfc4),
    metalness: 0.84,
    roughness: 0.30,
    envMapIntensity: 1.25,
  });
  const wireMat = new THREE.MeshPhysicalMaterial({
    color: new THREE.Color(0xc2c6c2),
    metalness: 0.85,
    roughness: 0.36,
    transparent: true,
    opacity: 0.72,
  });

  // Main tapered mast
  const mastMesh = new THREE.Mesh(new THREE.CylinderGeometry(0.006, 0.013, 1.56, 20), mastMat);
  mastMesh.position.set(0.0, 0.88, 0.0);
  vesselGroup.add(mastMesh);

  // Sleek boom + gooseneck collar
  const boomMat = new THREE.MeshPhysicalMaterial({
    color: new THREE.Color(0xc8c5ba),
    metalness: 0.74,
    roughness: 0.44,
    envMapIntensity: 1.0,
  });
  const boomGeo = new THREE.CylinderGeometry(0.006, 0.0075, 0.66, 14);
  boomGeo.rotateZ(Math.PI / 2);
  const boomMesh = new THREE.Mesh(boomGeo, boomMat);
  boomMesh.position.set(0.34, 0.215, 0.012);
  vesselGroup.add(boomMesh);

  // Gooseneck / boom vang diagonal strut (authentic sailboat mechanical detail!)
  vesselGroup.add(
    createWireMesh(new THREE.Vector3(0.01, 0.11, 0.0), new THREE.Vector3(0.24, 0.21, 0.01), 0.0038, boomMat)
  );

  // Swept-back twin mast spreaders (展帆横撑 — unmistakable real yacht silhouette!)
  const spreaderY = 1.02;
  const spPort = new THREE.Vector3(0.04, spreaderY, -0.15);
  const spStbd = new THREE.Vector3(0.04, spreaderY, 0.15);
  const spHub = new THREE.Vector3(0.0, spreaderY, 0.0);
  vesselGroup.add(createWireMesh(spHub, spPort, 0.0032, mastMat));
  vesselGroup.add(createWireMesh(spHub, spStbd, 0.0032, mastMat));

  // Taut hairline rigging wires: Forestay, Backstay, Port & Starboard Shrouds
  const mastHead = new THREE.Vector3(0.0, 1.63, 0.0);
  const jibHead = new THREE.Vector3(-0.01, 1.48, 0.0);
  const bowStem = new THREE.Vector3(-0.84, 0.165, 0.0);
  const sternStem = new THREE.Vector3(0.75, 0.115, 0.0);
  const chainPort = new THREE.Vector3(0.02, 0.105, -0.175);
  const chainStbd = new THREE.Vector3(0.02, 0.105, 0.175);

  vesselGroup.add(createWireMesh(jibHead, bowStem, 0.0022, wireMat));     // Forestay
  vesselGroup.add(createWireMesh(mastHead, sternStem, 0.0020, wireMat));  // Backstay
  vesselGroup.add(createWireMesh(mastHead, spPort, 0.0018, wireMat));     // Upper Port Shroud
  vesselGroup.add(createWireMesh(spPort, chainPort, 0.0018, wireMat));    // Lower Port Shroud
  vesselGroup.add(createWireMesh(mastHead, spStbd, 0.0018, wireMat));     // Upper Starboard Shroud
  vesselGroup.add(createWireMesh(spStbd, chainStbd, 0.0018, wireMat));    // Lower Starboard Shroud

  // Subtle brushed-metal mast luff slides (clips connecting mainsail cloth cleanly to the mast!)
  const slideGeo = new THREE.TorusGeometry(0.014, 0.0026, 8, 16);
  for (let i = 0; i < 7; i++) {
    const sy = 0.30 + (i / 6) * 1.18;
    const slide = new THREE.Mesh(slideGeo, mastMat);
    slide.rotation.x = Math.PI / 2;
    slide.position.set(0.008, sy, 0.0);
    vesselGroup.add(slide);
  }

  // 5. Internal Opal Warm-Gold Subsurface Backlight Aura Sprite
  const coreCanvas = document.createElement('canvas');
  coreCanvas.width = 128;
  coreCanvas.height = 128;
  const cctx = coreCanvas.getContext('2d');
  const cg = cctx.createRadialGradient(64, 64, 2, 64, 64, 64);
  cg.addColorStop(0, 'rgba(255, 224, 148, 0.90)');
  cg.addColorStop(0.35, 'rgba(232, 184, 96, 0.34)');
  cg.addColorStop(0.72, 'rgba(130, 198, 180, 0.08)');
  cg.addColorStop(1, 'rgba(0, 0, 0, 0)');
  cctx.fillStyle = cg;
  cctx.fillRect(0, 0, 128, 128);
  const coreTex = new THREE.CanvasTexture(coreCanvas);
  const coreMat = new THREE.SpriteMaterial({
    map: coreTex,
    transparent: true,
    depthWrite: false,
    blending: THREE.AdditiveBlending,
    opacity: 0.20,
  });
  const sssCoreSprite = new THREE.Sprite(coreMat);
  sssCoreSprite.position.set(0.02, 0.72, -0.09);
  sssCoreSprite.scale.set(0.75, 1.05, 1);
  vesselGroup.add(sssCoreSprite);

  // 6. 3D Suspended Warm-Gold Memory Stardust inside the sails (crisp micro-diamonds!)
  const memoryDust = createInternalStardust(24);
  vesselGroup.add(memoryDust);

  // 7. Bioluminescent Word-Infused Pearl Drop
  const bioDrop = new THREE.Mesh(
    new THREE.SphereGeometry(0.018, 16, 16),
    new THREE.MeshBasicMaterial({ color: new THREE.Color(0xffe7a8), transparent: true, opacity: 0 })
  );
  const dropHaloMat = new THREE.SpriteMaterial({
    map: coreTex,
    transparent: true,
    depthWrite: false,
    blending: THREE.AdditiveBlending,
    opacity: 0,
  });
  const dropHalo = new THREE.Sprite(dropHaloMat);
  dropHalo.scale.set(0.18, 0.18, 1);
  bioDrop.add(dropHalo);
  scene.add(bioDrop);

  // 8. Layer 3 (Far Sky): Velvety Twilight Sea-Mist Dome + Opal Left->Right Crisp Diamond Starfield
  const atmosphereBackdrop = createAtmosphereBackdrop();
  scene.add(atmosphereBackdrop);

  const skyStars = createDeepSkyStars();
  scene.add(skyStars);

  // 9. Layer 2 (Midground Spatial Frame): High-Detail Fractured Volcanic Basalt Cliffs (Opal 3-Layer Depth!)
  //    - 512px Sobel normal-mapped craggy stone facets & micro-granite grain (ZERO blurry blobs!)
  //    - Staggered Left foreground cliff + Right foreground cliff + Right farther misty ridge (exact Opal asymmetry)
  //    - Cleanly occludes the far L->R drifting stars and melts softly into the horizon sea-mist veil!
  const rockPBR = createVolcanicRockPBRTextures();
  const cliffMat = new THREE.MeshStandardMaterial({
    color: new THREE.Color(0xdbe0da),
    map: rockPBR.map,
    normalMap: rockPBR.normalMap,
    normalScale: new THREE.Vector2(1.45, 1.45),
    roughnessMap: rockPBR.roughnessMap,
    roughness: 0.96,
    metalness: 0.04,
    transparent: true,
    opacity: 0.24,
    side: THREE.DoubleSide,
  });

  // Slightly softer, atmospheric secondary back ridge tucked behind the right cliff (Opal staggered mountain depth!)
  const backRidgeMat = new THREE.MeshStandardMaterial({
    color: new THREE.Color(0xe2e7e1),
    map: rockPBR.map,
    normalMap: rockPBR.normalMap,
    normalScale: new THREE.Vector2(0.85, 0.85),
    roughnessMap: rockPBR.roughnessMap,
    roughness: 0.98,
    metalness: 0.02,
    transparent: true,
    opacity: 0.16,
    side: THREE.DoubleSide,
  });

  // Perspective-balanced positions (camera x = +0.66 shifts frustum center to x ≈ -0.31 at z = -2.0!)
  const leftCliffGeo = createHarborHeadlandGeometry({
    side: -1,
    width: 2.65,
    height: 2.15,
    depth: 1.25,
    seed: 1.4,
    steepness: 1.05,
  });
  const leftCliff = new THREE.Mesh(leftCliffGeo, cliffMat);
  leftCliff.position.set(-2.40, 0.0, -1.92);
  leftCliff.renderOrder = 1;
  scene.add(leftCliff);

  const rightCliffGeo = createHarborHeadlandGeometry({
    side: 1,
    width: 2.35,
    height: 1.98,
    depth: 1.20,
    seed: 3.7,
    steepness: 1.15,
  });
  const rightCliff = new THREE.Mesh(rightCliffGeo, cliffMat);
  rightCliff.position.set(1.96, 0.0, -1.88);
  rightCliff.renderOrder = 1;
  scene.add(rightCliff);

  const rightBackRidgeGeo = createHarborHeadlandGeometry({
    side: 1,
    width: 2.40,
    height: 1.56,
    depth: 0.85,
    seed: 6.2,
    steepness: 0.92,
  });
  const rightBackRidge = new THREE.Mesh(rightBackRidgeGeo, backRidgeMat);
  rightBackRidge.position.set(1.52, 0.0, -2.78);
  rightBackRidge.renderOrder = 0;
  scene.add(rightBackRidge);

  // Soft grazing harbor-mouth rim light that catches ONLY the razor-sharp basalt crags & micro-grit edges
  const harborRimLight = new THREE.PointLight(0xbce6d8, 1.8, 7.2, 1.35);
  harborRimLight.position.set(-0.20, 1.45, -1.25);
  scene.add(harborRimLight);

  // Soft horizon sea-mist veil blending cliff bases smoothly into the dark mirror sea (zero sharp waterline cut!)
  const horizonMistVeil = createHorizonMistVeil();
  horizonMistVeil.renderOrder = 2;
  scene.add(horizonMistVeil);

  // 10. Deep Mirror Still Water Plane at y = 0
  const waterMat = createMirrorWaterMaterial(reflRT.texture);
  const waterMesh = new THREE.Mesh(new THREE.PlaneGeometry(7.2, 5.4), waterMat);
  waterMesh.rotation.x = -Math.PI / 2;
  waterMesh.position.set(0, 0.0, 0.55);
  waterMesh.renderOrder = 3;
  scene.add(waterMesh);

  let dpr = Math.min(window.devicePixelRatio || 1, 2);
  let lastW = 0;
  let lastH = 0;
  let currentDarkBool = null;

  function resize() {
    const rect = canvas.getBoundingClientRect();
    const w = Math.max(1, Math.round(rect.width || 390));
    const h = Math.max(1, Math.round(rect.height || 248));
    dpr = Math.min(window.devicePixelRatio || 1, 2);

    if (w !== lastW || h !== lastH) {
      lastW = w;
      lastH = h;
      renderer.setPixelRatio(dpr);
      renderer.setSize(w, h, false);
      camera.aspect = w / h;
      camera.updateProjectionMatrix();

      const rw = Math.round(w * dpr);
      const rh = Math.round(h * dpr);
      waterMat.uniforms.uRes.value.set(rw, rh);
      reflRT.setSize(Math.max(1, Math.round(rw * 0.55)), Math.max(1, Math.round(rh * 0.55)));
    }
  }

  function applyThemeMaterials(isDarkVal) {
    const darkBool = isDarkVal >= 0.5;
    if (darkBool !== currentDarkBool) {
      currentDarkBool = darkBool;
      scene.environment = darkBool ? envDark : envLight;
    }

    liveBgColor.lerpColors(bgLightColor, bgDarkColor, isDarkVal);
    scene.background = liveBgColor;

    renderer.toneMappingExposure = THREE.MathUtils.lerp(1.04, 1.12, isDarkVal);
    keyLight.intensity = THREE.MathUtils.lerp(2.25, 1.85, isDarkVal);
    rimLight.intensity = THREE.MathUtils.lerp(1.15, 2.35, isDarkVal);

    // Real woven sailcloth color & backlit single-vs-double-layer cloth glow (ZERO glossy plastic!)
    jibMat.color.lerpColors(new THREE.Color(0xa6cfc4), new THREE.Color(0x3f6d63), isDarkVal);
    jibMat.emissive.lerpColors(new THREE.Color(0x88c2b3), new THREE.Color(0x4b8f7e), isDarkVal);
    jibMat.envMapIntensity = THREE.MathUtils.lerp(0.45, 0.62, isDarkVal);

    mainMat.color.lerpColors(new THREE.Color(0xf0ece2), new THREE.Color(0x828c88), isDarkVal);
    mainMat.emissive.lerpColors(new THREE.Color(0xefe2c6), new THREE.Color(0xb89c68), isDarkVal);
    mainMat.envMapIntensity = THREE.MathUtils.lerp(0.42, 0.58, isDarkVal);

    hullMat.color.lerpColors(new THREE.Color(0xeeede6), new THREE.Color(0x2c3230), isDarkVal);
    deckMat.color.lerpColors(new THREE.Color(0xcab292), new THREE.Color(0x7c654b), isDarkVal);
    mastMat.color.lerpColors(new THREE.Color(0xc2bfb4), new THREE.Color(0x88928e), isDarkVal);
    wireMat.color.lerpColors(new THREE.Color(0x7e8580), new THREE.Color(0x9fb0a8), isDarkVal);
    wireMat.opacity = THREE.MathUtils.lerp(0.52, 0.68, isDarkVal);

    // Midground Basalt Canyon Cliffs (Light: ultra-quiet Song-Dynasty misty hills | Dark: Opal carved volcanic basalt!)
    cliffMat.color.lerpColors(new THREE.Color(0xdce2dc), new THREE.Color(0x3a4340), isDarkVal);
    cliffMat.opacity = THREE.MathUtils.lerp(0.17, 1.0, isDarkVal);
    cliffMat.normalScale.setScalar(THREE.MathUtils.lerp(0.32, 1.65, isDarkVal));

    backRidgeMat.color.lerpColors(new THREE.Color(0xe4e9e4), new THREE.Color(0x4a5752), isDarkVal);
    backRidgeMat.opacity = THREE.MathUtils.lerp(0.11, 0.82, isDarkVal);
    backRidgeMat.normalScale.setScalar(THREE.MathUtils.lerp(0.22, 0.95, isDarkVal));

    harborRimLight.intensity = THREE.MathUtils.lerp(0.18, 3.1, isDarkVal);
  }

  function render(params) {
    resize();
    const { time: t, dark, listen, think, speak, voice, dropAge, parallaxX, parallaxY } = params;

    applyThemeMaterials(dark);

    // Calm heavy-keel moored buoyancy (zero lung pulsing, constant physical scale!)
    const heave = Math.sin(t * 0.94) * 0.010 + Math.sin(t * 0.52 + 1.3) * 0.004;
    const idleRollZ = Math.sin(t * 0.66 + 0.8) * 0.0075;
    const idlePitchX = Math.sin(t * 0.50 + 2.1) * 0.0055;

    const windLeanZ = -(listen * (0.018 + voice * 0.030) + speak * (voice * 0.014));
    const windYawY = -0.18 + listen * (voice * 0.032) + parallaxX * 0.05;

    vesselGroup.position.set(0.0, heave, 0.0);
    vesselGroup.rotation.set(idlePitchX + parallaxY * 0.02, windYawY, idleRollZ + windLeanZ);

    const windDepthBoost = 1.0 + (listen * voice * 0.14 + speak * voice * 0.07);
    mainMesh.scale.set(1.0, 1.0, windDepthBoost);
    jibMesh.scale.set(1.0, 1.0, windDepthBoost);

    // Thinking & Resonance: warm backlit cloth translucency intensifies cleanly through single-layer fabric
    // while double-layer seams, battens & corner patches cast authentic dark backlit silhouettes!
    const thinkPulse = 0.5 + 0.5 * Math.sin(t * 2.0);
    const clothGlowBase = THREE.MathUtils.lerp(0.11, 0.24, dark);
    mainMat.emissiveIntensity = clothGlowBase + think * (0.28 + thinkPulse * 0.12) + voice * 0.08;
    jibMat.emissiveIntensity = clothGlowBase * 0.9 + think * (0.18 + thinkPulse * 0.08) + voice * 0.06;

    sssHeartLight.intensity = THREE.MathUtils.lerp(1.0, 1.9, dark) + think * (1.9 + thinkPulse * 0.8) + voice * 0.45;
    sssHeartLight.position.set(
      THREE.MathUtils.lerp(0.08, 0.0, think),
      0.68 + think * (0.14 + 0.08 * Math.sin(t * 1.8)),
      -0.22
    );
    coreMat.opacity =
      THREE.MathUtils.lerp(0.10, 0.24, dark) +
      think * (0.28 + thinkPulse * 0.12) +
      voice * 0.08;
    sssCoreSprite.position.set(
      THREE.MathUtils.lerp(0.04, 0.0, think),
      0.68 + think * 0.14,
      -0.08
    );

    camera.position.set(
      baseCamPos.x + parallaxX * 0.16,
      baseCamPos.y - parallaxY * 0.06,
      baseCamPos.z
    );
    camera.lookAt(-0.02, 0.68, 0.0);

    // Bioluminescent Word-Infused Drop
    if (dropAge >= 0.0 && dropAge <= 0.26) {
      const fallT = Math.min(1.0, dropAge / 0.22);
      const y = THREE.MathUtils.lerp(0.24, 0.005, fallT * fallT);
      const fade = THREE.MathUtils.smoothstep(fallT, 0.0, 0.14) * (1.0 - THREE.MathUtils.smoothstep(fallT, 0.84, 1.0));
      bioDrop.visible = true;
      bioDrop.position.set(0.60, y, 0.08);
      bioDrop.material.opacity = fade * 0.98;
      dropHaloMat.opacity = fade * (dark > 0.5 ? 1.0 : 0.78);
    } else {
      bioDrop.visible = false;
    }

    memoryDust.material.uniforms.uTime.value = t;
    memoryDust.material.uniforms.uDark.value = dark;
    memoryDust.material.uniforms.uThink.value = think;
    skyStars.material.uniforms.uTime.value = t;
    skyStars.material.uniforms.uDark.value = dark;
    atmosphereBackdrop.material.uniforms.uDark.value = dark;
    atmosphereBackdrop.material.uniforms.uThink.value = think;
    horizonMistVeil.material.uniforms.uDark.value = dark;

    waterMat.uniforms.uTime.value = t;
    waterMat.uniforms.uDark.value = dark;
    waterMat.uniforms.uListen.value = listen;
    waterMat.uniforms.uThink.value = think;
    waterMat.uniforms.uVoice.value = voice;
    waterMat.uniforms.uDropAge.value = dropAge;
    waterMat.uniforms.uImpactPos.value.set(0.60, 0.08);

    // Pass 1: Real 3D Inverted Mirror Reflection (vessel only over clean backdrop)
    waterMesh.visible = false;
    skyStars.visible = false;
    atmosphereBackdrop.visible = false;
    leftCliff.visible = false;
    rightCliff.visible = false;
    rightBackRidge.visible = false;
    horizonMistVeil.visible = false;
    const savedScaleY = vesselGroup.scale.y;
    const savedPosY = vesselGroup.position.y;
    const savedRotZ = vesselGroup.rotation.z;
    const savedRotX = vesselGroup.rotation.x;

    vesselGroup.scale.y = -1;
    vesselGroup.position.y = -savedPosY;
    vesselGroup.rotation.z = -savedRotZ;
    vesselGroup.rotation.x = -savedRotX;

    renderer.setRenderTarget(reflRT);
    renderer.render(scene, camera);

    // Pass 2: Main 3-Layer 3D PBR Scene (Far Sky+Stars -> Midground Cliffs -> Bright Hero Boat -> Mirror Water)
    vesselGroup.scale.y = savedScaleY;
    vesselGroup.position.y = savedPosY;
    vesselGroup.rotation.z = savedRotZ;
    vesselGroup.rotation.x = savedRotX;
    waterMesh.visible = true;
    skyStars.visible = true;
    atmosphereBackdrop.visible = true;
    leftCliff.visible = true;
    rightCliff.visible = true;
    rightBackRidge.visible = true;
    horizonMistVeil.visible = true;

    renderer.setRenderTarget(null);
    renderer.render(scene, camera);
  }

  resize();
  return { resize, render };
};
