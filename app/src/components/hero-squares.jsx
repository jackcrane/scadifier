import React, { useEffect, useRef } from "react";
import * as THREE from "three";

export const HeroSquares = ({
  gridSize = 40,
  spacing = 1,
  squareSize = 0.99,
  initialExtrusionRate = 0.05,
  extrusionRate = 0.05,
  accentRate = 0.01,
  maxHeight = 0.3,
  animationSpeed = 0.1,
  exclusionRadiusX = 100,
  exclusionRadiusY = 100,
  accentColors = [
    ["hsl(0, 100%, 90%)", "hsl(0, 100%, 60%)"],
    ["#ffffff", "#c5c5c5"],
  ],
  background = "#ffffff",
  strokeColor = "#dedede",
  strokeWidth = 1,
  perspective = 35,
  cameraPosition = [12, 15, 18],
  className,
  style,
}) => {
  const containerRef = useRef(null);

  useEffect(() => {
    const container = containerRef.current;
    if (!container) return;

    const scene = new THREE.Scene();
    scene.background = new THREE.Color(background);

    const camera = new THREE.OrthographicCamera(-10, 10, 10, -10, 0.1, 1000);

    camera.position.set(...cameraPosition);
    camera.lookAt(0, 0, 0);

    const renderer = new THREE.WebGLRenderer({
      antialias: true,
      alpha: false,
    });

    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    renderer.setSize(container.clientWidth, container.clientHeight);
    container.appendChild(renderer.domElement);

    const ambientLight = new THREE.AmbientLight(0xffffff, 2);
    scene.add(ambientLight);

    const directionalLight = new THREE.DirectionalLight(0xffffff, 1.5);
    directionalLight.position.set(5, 10, 7);
    scene.add(directionalLight);

    const group = new THREE.Group();
    scene.add(group);

    const total = gridSize * gridSize;
    const half = (gridSize - 1) / 2;

    const squares = [];

    const baseMaterial = new THREE.MeshStandardMaterial({
      color: 0xffffff,
      roughness: 1,
      metalness: 0,
    });

    const edgeMaterial = new THREE.LineBasicMaterial({
      color: strokeColor,
    });

    const geometry = new THREE.BoxGeometry(squareSize, 1, squareSize);

    const edgesGeometry = new THREE.EdgesGeometry(geometry);

    const random = (min, max) => Math.random() * (max - min) + min;

    for (let i = 0; i < gridSize; i++) {
      for (let j = 0; j < gridSize; j++) {
        const x = i - half;
        const z = j - half;

        const mesh = new THREE.Mesh(geometry, baseMaterial.clone());

        const isAccent = Math.random() < accentRate;

        let fill = "#ffffff";
        let stroke = strokeColor;

        if (isAccent && accentColors.length) {
          const pair =
            accentColors[Math.floor(Math.random() * accentColors.length)];
          [fill, stroke] = pair;
        }

        mesh.material.color.set(fill);

        const edges = new THREE.LineSegments(
          edgesGeometry,
          new THREE.LineBasicMaterial({ color: stroke }),
        );

        const isNearCenter =
          Math.abs(x * spacing) <= exclusionRadiusX / 40 &&
          Math.abs(z * spacing) <= exclusionRadiusY / 40;

        const initiallyRaised =
          !isNearCenter && Math.random() < initialExtrusionRate;

        const height = initiallyRaised ? random(maxHeight * 0.5, maxHeight) : 0;

        mesh.scale.y = Math.max(height, 0.001);
        mesh.position.set(x * spacing, height / 2, z * spacing);

        edges.scale.y = Math.max(height, 0.001);
        edges.position.copy(mesh.position);

        group.add(mesh);
        group.add(edges);

        squares.push({
          mesh,
          edges,
          height,
          target: initiallyRaised ? 0 : null,
          isNearCenter,
          delay: random(0, 8),
          accent: isAccent,
        });
      }
    }

    const clock = new THREE.Clock();

    const animate = () => {
      const delta = Math.min(clock.getDelta(), 0.05);
      const elapsed = clock.elapsedTime;

      squares.forEach((square) => {
        const { mesh, edges } = square;

        // Start a new transition when the previous one finishes.
        if (square.target === null) {
          square.delay -= delta;

          if (square.delay <= 0) {
            const shouldRise =
              !square.isNearCenter && Math.random() < extrusionRate;

            square.target = shouldRise ? maxHeight : 0;
          }
        }

        if (square.target !== null) {
          const direction = square.target > square.height ? 1 : -1;

          square.height += direction * animationSpeed * delta;

          if (
            (direction > 0 && square.height >= square.target) ||
            (direction < 0 && square.height <= square.target)
          ) {
            square.height = square.target;
            square.target = null;
            square.delay = random(0.5, 4);
          }
        }

        const h = Math.max(square.height, 0.001);

        mesh.scale.y = h;
        mesh.position.y = h / 2;

        edges.scale.y = h;
        edges.position.y = h / 2;
      });

      renderer.render(scene, camera);
    };

    renderer.setAnimationLoop(animate);

    const resizeObserver = new ResizeObserver(() => {
      const width = container.clientWidth;
      const height = container.clientHeight;

      const aspect = width / height;
      const viewSize = gridSize * spacing * 0.65;

      camera.left = (-viewSize * aspect) / 2;
      camera.right = (viewSize * aspect) / 2;
      camera.top = viewSize / 2;
      camera.bottom = -viewSize / 2;
      camera.updateProjectionMatrix();

      renderer.setSize(width, height);
    });

    resizeObserver.observe(container);

    return () => {
      renderer.setAnimationLoop(null);
      resizeObserver.disconnect();

      group.traverse((object) => {
        if (object.geometry && object.geometry !== geometry) {
          object.geometry.dispose();
        }
        if (object.material && object.material !== baseMaterial) {
          if (Array.isArray(object.material)) {
            object.material.forEach((material) => material.dispose());
          } else {
            object.material.dispose();
          }
        }
      });

      geometry.dispose();
      edgesGeometry.dispose();
      baseMaterial.dispose();
      edgeMaterial.dispose();
      renderer.dispose();

      if (renderer.domElement.parentNode === container) {
        container.removeChild(renderer.domElement);
      }
    };
  }, [
    gridSize,
    spacing,
    squareSize,
    initialExtrusionRate,
    extrusionRate,
    accentRate,
    maxHeight,
    animationSpeed,
    exclusionRadiusX,
    exclusionRadiusY,
    accentColors,
    background,
    strokeColor,
    cameraPosition,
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
