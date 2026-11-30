import React, { useEffect, useRef } from "react";
import * as THREE from "three";
import { LineMaterial } from "three/addons/lines/LineMaterial.js";
import { LineSegments2 } from "three/addons/lines/LineSegments2.js";
import { LineSegmentsGeometry } from "three/addons/lines/LineSegmentsGeometry.js";

const DEFAULT_ACCENTS = [
  ["hsl(0, 100%, 90%)", "hsl(0, 100%, 60%)"],
  ["#ffffff", "#c5c5c5"],
];

// The brand's own colors, kept light so the grid stays quiet.
export const BRAND_ACCENTS = [
  ["#dbe7ff", "#2563eb"],
  ["#ffe3c2", "#ff8c00"],
  ["#ffd6d6", "#dc2626"],
];

const CAMERA_POSITION = [12, 15, 18];

// Low-density screens render at twice their resolution to smooth the edges.
const MIN_PIXEL_RATIO = 2;
const MAX_PIXEL_RATIO = 3;

const random = (min, max) => Math.random() * (max - min) + min;

export const HeroSquares = ({
  // Screen pixels per grid unit, so squares keep their size at any viewport.
  cellSize = 24,
  squareSize = 0.96,
  initialExtrusionRate = 0.1,
  extrusionRate = 0.1,
  accentRate = 0.018,
  maxHeight = 0.4,
  animationSpeed = 0.2,
  // Squares within this many units of the center never rise.
  exclusionRadius = 2.5,
  accentColors = DEFAULT_ACCENTS,
  background = "#ffffff",
  strokeColor = "#dedede",
  // In CSS pixels.
  strokeWidth = 1,
  // Keeps the canvas at least a window tall, for a container that animates its
  // height. Leave off for small, fixed boxes.
  fillWindow = false,
  className,
  style,
}) => {
  const containerRef = useRef(null);

  useEffect(() => {
    const container = containerRef.current;
    if (!container) return;

    const scene = new THREE.Scene();
    scene.background = new THREE.Color(background);

    const camera = new THREE.OrthographicCamera(-10, 10, 10, -10, 0.1, 2000);

    // Far enough back that a large grid is never clipped by the near plane.
    camera.position.set(...CAMERA_POSITION).multiplyScalar(20);
    camera.lookAt(0, 0, 0);

    const renderer = new THREE.WebGLRenderer({ antialias: true });
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    renderer.domElement.style.display = "block";
    container.appendChild(renderer.domElement);

    scene.add(new THREE.AmbientLight(0xffffff, 2));

    const directionalLight = new THREE.DirectionalLight(0xffffff, 1.5);
    directionalLight.position.set(5, 10, 7);
    scene.add(directionalLight);

    const boxGeometry = new THREE.BoxGeometry(squareSize, 1, squareSize);
    const edgeTemplate = new THREE.EdgesGeometry(boxGeometry);
    const edgeVertices = edgeTemplate.attributes.position;

    // The fill is pushed back slightly so the outlines don't flicker into it.
    const fillMaterial = new THREE.MeshStandardMaterial({
      color: 0xffffff,
      roughness: 1,
      metalness: 0,
      polygonOffset: true,
      polygonOffsetFactor: 1,
      polygonOffsetUnits: 1,
    });

    // Drawn as thin quads, not GL lines, so they antialias evenly.
    const edgeMaterial = new LineMaterial({
      vertexColors: true,
      linewidth: strokeWidth,
    });

    // Every square is drawn by one instanced mesh and one set of lines, so a
    // screen-filling grid stays at two draw calls.
    let grid = null;
    let gridHalf = 0;

    const matrix = new THREE.Matrix4();

    const setHeight = (index, height) => {
      const { fills, lines, squares } = grid;
      const { x, z } = squares[index];
      const h = Math.max(height, 0.001);

      matrix.makeScale(1, h, 1).setPosition(x, h / 2, z);
      fills.setMatrixAt(index, matrix);

      const positions = lines.geometry.attributes.instanceStart.data.array;

      for (let v = 0; v < edgeVertices.count; v++) {
        positions[(index * edgeVertices.count + v) * 3 + 1] =
          (edgeVertices.getY(v) + 0.5) * h;
      }
    };

    const disposeGrid = () => {
      if (!grid) return;

      scene.remove(grid.fills, grid.lines);
      grid.fills.dispose();
      grid.lines.geometry.dispose();
    };

    // Squares cover -half..half on both axes. Existing ones keep their state
    // when the grid grows.
    const buildGrid = (half) => {
      const previous = new Map(
        grid?.squares.map((square) => [`${square.x},${square.z}`, square]),
      );

      disposeGrid();
      gridHalf = half;

      const squares = [];

      for (let x = -half; x <= half; x++) {
        for (let z = -half; z <= half; z++) {
          const existing = previous.get(`${x},${z}`);

          if (existing) {
            squares.push(existing);
            continue;
          }

          let fill = "#ffffff";
          let stroke = strokeColor;

          if (Math.random() < accentRate && accentColors.length) {
            [fill, stroke] =
              accentColors[Math.floor(Math.random() * accentColors.length)];
          }

          const isNearCenter =
            Math.abs(x) <= exclusionRadius && Math.abs(z) <= exclusionRadius;

          const initiallyRaised =
            !isNearCenter && Math.random() < initialExtrusionRate;

          squares.push({
            x,
            z,
            fill,
            stroke,
            isNearCenter,
            height: initiallyRaised ? random(maxHeight * 0.5, maxHeight) : 0,
            target: initiallyRaised ? 0 : null,
            delay: random(0, 5),
          });
        }
      }

      const fills = new THREE.InstancedMesh(
        boxGeometry,
        fillMaterial,
        squares.length,
      );

      const vertexCount = squares.length * edgeVertices.count;
      const positions = new Float32Array(vertexCount * 3);
      const colors = new Float32Array(vertexCount * 3);
      const color = new THREE.Color();

      squares.forEach((square, index) => {
        fills.setColorAt(index, color.set(square.fill));
        color.set(square.stroke);

        for (let v = 0; v < edgeVertices.count; v++) {
          const offset = (index * edgeVertices.count + v) * 3;

          positions[offset] = square.x + edgeVertices.getX(v);
          positions[offset + 2] = square.z + edgeVertices.getZ(v);
          color.toArray(colors, offset);
        }
      });

      // Both arrays are read as pairs of points, one pair per edge.
      const lineGeometry = new LineSegmentsGeometry();
      lineGeometry.setPositions(positions);
      lineGeometry.setColors(colors);

      const lines = new LineSegments2(lineGeometry, edgeMaterial);

      fills.frustumCulled = false;
      lines.frustumCulled = false;

      grid = { fills, lines, squares };
      squares.forEach((square, index) => setHeight(index, square.height));
      scene.add(fills, lines);
    };

    // How far the grid must reach for the camera to see nothing but squares:
    // cast the view's corners onto the ground.
    const requiredHalf = () => {
      camera.updateMatrixWorld();

      const direction = camera.getWorldDirection(new THREE.Vector3());
      const corners = [
        [-1, -1],
        [-1, 1],
        [1, -1],
        [1, 1],
      ];

      const reach = corners.map(([x, y]) => {
        const point = new THREE.Vector3(x, y, 0).unproject(camera);

        point.addScaledVector(direction, -point.y / direction.y);

        return Math.max(Math.abs(point.x), Math.abs(point.z));
      });

      return Math.ceil(Math.max(...reach)) + 1;
    };

    let canvasWidth = 0;
    let canvasHeight = 0;

    // Reallocating the canvas is slow, and the hero animates its height. So with
    // fillWindow the canvas is at least a window tall and the container clips it:
    // it is only resized when the width changes or the container outgrows it.
    const resize = () => {
      const width = container.clientWidth;
      if (!width || !container.clientHeight) return;
      if (width === canvasWidth && container.clientHeight <= canvasHeight) {
        return;
      }

      const height = fillWindow
        ? Math.max(container.clientHeight, canvasHeight, window.innerHeight)
        : container.clientHeight;

      canvasWidth = width;
      canvasHeight = height;

      camera.left = -width / cellSize / 2;
      camera.right = width / cellSize / 2;
      camera.top = height / cellSize / 2;
      camera.bottom = -height / cellSize / 2;
      camera.updateProjectionMatrix();

      renderer.setPixelRatio(
        THREE.MathUtils.clamp(
          window.devicePixelRatio,
          MIN_PIXEL_RATIO,
          MAX_PIXEL_RATIO,
        ),
      );
      renderer.setSize(width, height);

      const half = requiredHalf();
      if (half > gridHalf) buildGrid(half);

      // Resizing clears the canvas, so draw again before the browser paints.
      renderer.render(scene, camera);
    };

    resize();

    // People who ask for less motion get the grid as a still pattern.
    const reduceMotion = window.matchMedia(
      "(prefers-reduced-motion: reduce)",
    ).matches;

    const clock = new THREE.Clock();

    const animate = () => {
      if (!grid) return;

      const delta = reduceMotion ? 0 : Math.min(clock.getDelta(), 0.05);
      let moved = false;

      grid.squares.forEach((square, index) => {
        // Start a new transition when the previous one finishes.
        if (square.target === null) {
          square.delay -= delta;

          if (square.delay <= 0) {
            const shouldRise =
              !square.isNearCenter && Math.random() < extrusionRate;

            square.target = shouldRise ? maxHeight : 0;
          }
        }

        if (square.target === null) return;

        const previous = square.height;
        const direction = square.target > square.height ? 1 : -1;

        square.height += direction * animationSpeed * delta;

        if (
          (direction > 0 && square.height >= square.target) ||
          (direction < 0 && square.height <= square.target)
        ) {
          square.height = square.target;
          square.target = null;
          square.delay = random(0.4, 3);
        }

        if (square.height !== previous) {
          setHeight(index, square.height);
          moved = true;
        }
      });

      if (moved) {
        grid.fills.instanceMatrix.needsUpdate = true;
        grid.lines.geometry.attributes.instanceStart.data.needsUpdate = true;
        renderer.render(scene, camera);
      }
    };

    // Only animate while some of the grid is on screen.
    const visibilityObserver = new IntersectionObserver(([entry]) => {
      renderer.setAnimationLoop(entry.isIntersecting ? animate : null);
    });
    visibilityObserver.observe(container);

    const resizeObserver = new ResizeObserver(resize);
    resizeObserver.observe(container);

    return () => {
      renderer.setAnimationLoop(null);
      resizeObserver.disconnect();
      visibilityObserver.disconnect();
      disposeGrid();
      boxGeometry.dispose();
      edgeTemplate.dispose();
      fillMaterial.dispose();
      edgeMaterial.dispose();
      renderer.dispose();
      renderer.domElement.remove();
    };
  }, [
    cellSize,
    squareSize,
    initialExtrusionRate,
    extrusionRate,
    accentRate,
    maxHeight,
    animationSpeed,
    exclusionRadius,
    accentColors,
    background,
    strokeColor,
    strokeWidth,
    fillWindow,
  ]);

  return (
    <div
      ref={containerRef}
      className={className}
      style={{
        width: "100%",
        height: "100%",
        overflow: "hidden",
        ...style,
      }}
    />
  );
};
