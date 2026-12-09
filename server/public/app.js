(() => {
  const MAPS = [
    { id: 0, name: "ALPINE VALLEY", img: "/game-assets/maps/map_valley.png", ridge: "#283629", ridgeStroke: "#688263" },
    { id: 1, name: "BURNED CITY", img: "/game-assets/maps/map_ruins.png", ridge: "#2D2523", ridgeStroke: "#8C6858" },
    { id: 2, name: "NEON HARBOR", img: "/game-assets/maps/map_night.png", ridge: "#172030", ridgeStroke: "#4C6A91" },
    { id: 3, name: "MOONLIT HILLS", img: "/game-assets/maps/map_rural.png", ridge: "#1F2A26", ridgeStroke: "#5E7B70" },
    { id: 4, name: "SUNSET COAST", img: "/game-assets/maps/map_sunset.png", ridge: "#332220", ridgeStroke: "#B06D4E" },
  ];

  const TANKS = [
    {
      id: "abram_green",
      name: "Abram Green",
      hp: 120,
      img: "/game-assets/preview_tank_player.png",
      role: "Unit utama kampanye dan pilihan standar duel 1v1 dengan siluet seimbang di seluruh kontur medan.",
    },
    {
      id: "abram_red",
      name: "Abram Red",
      hp: 120,
      img: "/game-assets/preview_tank_enemy.png",
      role: "Varian tempur berlapis merah menyala—mudah dibaca saat duel cepat di peta malam maupun lembah.",
    },
    {
      id: "abram_blue",
      name: "Abram Blue",
      hp: 120,
      img: "/game-assets/preview_tank_enemy2.png",
      role: "Unit artileri lapis biru baja untuk pemain yang menyukai kontras tajam di medan kota terbakar.",
    },
    {
      id: "challenger",
      name: "Challenger",
      hp: 120,
      img: "/game-assets/preview_tank_enemy3.png",
      role: "Lambung berprofil berat dengan kubah panjang, favorit di fase draft pick untuk duel jarak jauh.",
    },
    {
      id: "bronze_fang",
      name: "Bronze Fang",
      hp: 120,
      img: "/game-assets/preview_tank_bronze.png",
      role: "Lapis perunggu tempa beraksen gelap—tampil kokoh di medan senja dan perbukitan berbatu.",
    },
    {
      id: "violet_titan",
      name: "Violet Titan",
      hp: 120,
      img: "/game-assets/preview_tank_violet.png",
      role: "Unit artileri berpelat ungu gelap yang mencolok saat tampil di hadapan 5 penonton live.",
    },
    {
      id: "teal_hover",
      name: "Teal Hover",
      hp: 120,
      img: "/game-assets/preview_tank_teal.png",
      role: "Desain lambung eksperimental berwarna teal baja untuk gaya bermain agresif di semua arena.",
    },
  ];

  const prefersReducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  // ------------------------------------------------------------------ Toast
  const toastEl = document.getElementById("toast");
  let toastTimer = null;

  function showToast(msg) {
    if (!toastEl) return;
    toastEl.textContent = msg;
    toastEl.hidden = false;
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      toastEl.hidden = true;
    }, 2400);
  }

  // ---------------------------------------------------------- Hangar & Range
  const rangeCanvas = document.getElementById("range-canvas");
  const ctx = rangeCanvas ? rangeCanvas.getContext("2d") : null;
  const rangeMapBg = document.getElementById("range-map-bg");
  const hudMapName = document.getElementById("hud-map-name");
  const hudTankName = document.getElementById("hud-tank-name");
  const angleSlider = document.getElementById("angle-slider");
  const powerSlider = document.getElementById("power-slider");
  const angleVal = document.getElementById("angle-val");
  const powerVal = document.getElementById("power-val");
  const fireBtn = document.getElementById("fire-btn");
  const mapStrip = document.getElementById("map-strip");
  const tankPicker = document.getElementById("tank-picker");
  const specTankImg = document.getElementById("spec-tank-img");
  const specTankTitle = document.getElementById("spec-tank-title");
  const specTankRole = document.getElementById("spec-tank-role");
  const specTankHp = document.getElementById("spec-tank-hp");

  let selectedMapIdx = 0;
  let selectedTankIdx = 0;
  let angleDeg = 44;
  let powerPct = 72;
  let spriteCache = new Map();
  let activeShot = null;
  let lastImpact = null;
  let rafId = null;

  const GRAVITY = 520;
  const W = 760;
  const H = 400;

  function terrainHeight(x) {
    const t = x / W;
    const base = H * 0.78;
    const hillLeft = Math.exp(-Math.pow((t - 0.16) / 0.14, 2)) * 32;
    const dipMid = -Math.exp(-Math.pow((t - 0.48) / 0.18, 2)) * 22;
    const hillRight = Math.exp(-Math.pow((t - 0.82) / 0.16, 2)) * 42;
    const ripple = Math.sin(t * 19.0) * 3.5;
    return base - hillLeft - dipMid - hillRight + ripple;
  }

  function getMuzzleOrigin() {
    const tx = W * 0.17;
    const ty = terrainHeight(tx) - 26;
    const rad = (angleDeg * Math.PI) / 180;
    return {
      tankX: tx,
      tankY: terrainHeight(tx),
      x: tx + 18 + Math.cos(rad) * 20,
      y: ty - Math.sin(rad) * 20,
      vx: Math.cos(rad) * (powerPct * 6.7),
      vy: -Math.sin(rad) * (powerPct * 6.7),
    };
  }

  function getTargetPos() {
    const tx = W * 0.81;
    return { x: tx, y: terrainHeight(tx) };
  }

  function loadSprite(src) {
    if (spriteCache.has(src)) return spriteCache.get(src);
    const img = new Image();
    img.src = src;
    img.onload = () => drawRange();
    spriteCache.set(src, img);
    return img;
  }

  function drawRange() {
    if (!ctx) return;
    const map = MAPS[selectedMapIdx];
    const tank = TANKS[selectedTankIdx];

    ctx.clearRect(0, 0, W, H);

    // Subtle elevation grid lines in top-right quadrant for range calibration
    ctx.save();
    ctx.strokeStyle = "rgba(244, 239, 230, 0.12)";
    ctx.lineWidth = 1;
    for (let gx = 120; gx < W; gx += 120) {
      ctx.beginPath();
      ctx.moveTo(gx, 44);
      ctx.lineTo(gx, H);
      ctx.stroke();
    }
    ctx.restore();

    // Terrain ridge silhouette
    ctx.save();
    ctx.beginPath();
    ctx.moveTo(0, H);
    for (let x = 0; x <= W; x += 6) {
      ctx.lineTo(x, terrainHeight(x));
    }
    ctx.lineTo(W, H);
    ctx.closePath();
    ctx.fillStyle = map.ridge;
    ctx.fill();
    ctx.strokeStyle = map.ridgeStroke;
    ctx.lineWidth = 2.5;
    ctx.stroke();
    ctx.restore();

    // Aiming arc preview (dashed trajectory guide)
    const origin = getMuzzleOrigin();
    ctx.save();
    ctx.beginPath();
    ctx.setLineDash([6, 6]);
    ctx.strokeStyle = "rgba(230, 159, 42, 0.72)";
    ctx.lineWidth = 2;
    let first = true;
    for (let t = 0; t <= 2.4; t += 0.045) {
      const px = origin.x + origin.vx * t;
      const py = origin.y + origin.vy * t + 0.5 * GRAVITY * t * t;
      if (px > W || py > terrainHeight(Math.min(W, Math.max(0, px)))) break;
      if (first) {
        ctx.moveTo(px, py);
        first = false;
      } else {
        ctx.lineTo(px, py);
      }
    }
    ctx.stroke();
    ctx.restore();

    // Target marker on opposite ridge
    const target = getTargetPos();
    ctx.save();
    ctx.strokeStyle = "#E69F2A";
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.arc(target.x, target.y - 16, 14, 0, Math.PI * 2);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(target.x - 20, target.y - 16);
    ctx.lineTo(target.x + 20, target.y - 16);
    ctx.moveTo(target.x, target.y - 36);
    ctx.lineTo(target.x, target.y + 2);
    ctx.stroke();
    ctx.fillStyle = "rgba(17, 20, 24, 0.85)";
    ctx.fillRect(target.x - 30, target.y - 52, 60, 17);
    ctx.fillStyle = "#F4EFE6";
    ctx.font = "600 10px 'JetBrains Mono', monospace";
    ctx.textAlign = "center";
    ctx.fillText("TARGET", target.x, target.y - 40);
    ctx.restore();

    // Draw real tank sprite seated on left ridge
    const sprite = loadSprite(tank.img);
    if (sprite.complete && sprite.naturalWidth > 0) {
      const drawH = 54;
      const drawW = (sprite.naturalWidth / sprite.naturalHeight) * drawH;
      ctx.save();
      ctx.imageSmoothingEnabled = false;
      ctx.drawImage(sprite, origin.tankX - drawW * 0.48, origin.tankY - drawH + 5, drawW, drawH);
      ctx.restore();
    }

    // Active projectile & trail
    if (activeShot) {
      ctx.save();
      if (activeShot.trail.length > 1) {
        ctx.beginPath();
        activeShot.trail.forEach((pt, idx) => {
          if (idx === 0) ctx.moveTo(pt.x, pt.y);
          else ctx.lineTo(pt.x, pt.y);
        });
        ctx.strokeStyle = "#E69F2A";
        ctx.lineWidth = 3;
        ctx.stroke();
      }
      ctx.fillStyle = "#FFF4D6";
      ctx.beginPath();
      ctx.arc(activeShot.x, activeShot.y, 5, 0, Math.PI * 2);
      ctx.fill();
      ctx.restore();
    }

    // Impact ring & hit verdict
    if (lastImpact) {
      const age = (performance.now() - lastImpact.at) / 1000;
      const alpha = Math.max(0, 1 - age / 2.2);
      if (alpha > 0) {
        const radius = 10 + Math.min(1, age * 2.5) * 26;
        ctx.save();
        ctx.strokeStyle = lastImpact.hit
          ? `rgba(56, 168, 108, ${alpha})`
          : `rgba(200, 70, 48, ${alpha})`;
        ctx.lineWidth = 3;
        ctx.beginPath();
        ctx.arc(lastImpact.x, lastImpact.y, radius, 0, Math.PI * 2);
        ctx.stroke();

        ctx.fillStyle = `rgba(17, 20, 24, ${Math.min(0.9, alpha)})`;
        const label = lastImpact.hit ? "TEPAT SASARAN!" : `JARAK ${Math.round(lastImpact.dist)}m`;
        ctx.font = "700 11px 'JetBrains Mono', monospace";
        const tw = ctx.measureText(label).width + 16;
        const bx = Math.min(W - tw - 8, Math.max(8, lastImpact.x - tw / 2));
        const by = Math.max(46, lastImpact.y - 44);
        ctx.fillRect(bx, by, tw, 22);
        ctx.fillStyle = lastImpact.hit ? "#6CE0A0" : "#F4EFE6";
        ctx.textAlign = "center";
        ctx.fillText(label, bx + tw / 2, by + 15);
        ctx.restore();
      } else {
        lastImpact = null;
      }
    }
  }

  function stepAnimation(now) {
    let keepRunning = false;
    if (activeShot) {
      const dt = Math.min(0.032, (now - activeShot.lastTime) / 1000);
      activeShot.lastTime = now;
      activeShot.t += dt;
      const nx = activeShot.x0 + activeShot.vx * activeShot.t;
      const ny = activeShot.y0 + activeShot.vy * activeShot.t + 0.5 * GRAVITY * activeShot.t * activeShot.t;
      activeShot.x = nx;
      activeShot.y = ny;
      activeShot.trail.push({ x: nx, y: ny });
      if (activeShot.trail.length > 26) activeShot.trail.shift();

      const groundY = terrainHeight(Math.min(W, Math.max(0, nx)));
      if (nx > W || nx < 0 || ny >= groundY) {
        const target = getTargetPos();
        const dist = Math.hypot(nx - target.x, Math.min(ny, groundY) - (target.y - 16));
        lastImpact = {
          x: Math.min(W - 8, Math.max(8, nx)),
          y: Math.min(groundY, H - 8),
          hit: dist <= 34,
          dist,
          at: performance.now(),
        };
        activeShot = null;
        keepRunning = true;
      } else {
        keepRunning = true;
      }
    } else if (lastImpact && (now - lastImpact.at) < 2300) {
      keepRunning = true;
    }

    drawRange();
    if (keepRunning) {
      rafId = requestAnimationFrame(stepAnimation);
    } else {
      rafId = null;
    }
  }

  function fireTestShot() {
    const origin = getMuzzleOrigin();
    if (prefersReducedMotion) {
      // Compute impact immediately without animation loop
      let impactX = origin.x;
      let impactY = origin.y;
      for (let t = 0.02; t <= 4.0; t += 0.015) {
        const px = origin.x + origin.vx * t;
        const py = origin.y + origin.vy * t + 0.5 * GRAVITY * t * t;
        const gy = terrainHeight(Math.min(W, Math.max(0, px)));
        if (px > W || py >= gy) {
          impactX = Math.min(W - 8, px);
          impactY = gy;
          break;
        }
      }
      const target = getTargetPos();
      const dist = Math.hypot(impactX - target.x, impactY - (target.y - 16));
      lastImpact = { x: impactX, y: impactY, hit: dist <= 34, dist, at: performance.now() };
      drawRange();
      return;
    }

    activeShot = {
      x0: origin.x,
      y0: origin.y,
      x: origin.x,
      y: origin.y,
      vx: origin.vx,
      vy: origin.vy,
      t: 0,
      lastTime: performance.now(),
      trail: [{ x: origin.x, y: origin.y }],
    };
    if (!rafId) {
      rafId = requestAnimationFrame(stepAnimation);
    }
  }

  function renderMapSelector() {
    if (!mapStrip) return;
    mapStrip.innerHTML = "";
    MAPS.forEach((m, idx) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "map-chip";
      btn.setAttribute("role", "radio");
      btn.setAttribute("aria-checked", idx === selectedMapIdx ? "true" : "false");
      btn.innerHTML = `<img src="${m.img}" alt="Peta ${m.name}" loading="lazy"><span>${m.name}</span>`;
      btn.addEventListener("click", () => {
        selectedMapIdx = idx;
        if (rangeMapBg) {
          rangeMapBg.src = m.img;
          rangeMapBg.alt = `Peta ${m.name}`;
        }
        if (hudMapName) hudMapName.textContent = m.name;
        renderMapSelector();
        drawRange();
      });
      mapStrip.appendChild(btn);
    });
  }

  function renderTankPicker() {
    if (!tankPicker) return;
    tankPicker.innerHTML = "";
    TANKS.forEach((tk, idx) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "tank-btn";
      btn.setAttribute("role", "radio");
      btn.setAttribute("aria-checked", idx === selectedTankIdx ? "true" : "false");
      btn.innerHTML = `<img src="${tk.img}" alt="" loading="lazy"><span class="tank-btn-name">${tk.name}</span>`;
      btn.addEventListener("click", () => {
        selectedTankIdx = idx;
        updateTankSheet();
        renderTankPicker();
        drawRange();
      });
      tankPicker.appendChild(btn);
    });
  }

  function updateTankSheet() {
    const tk = TANKS[selectedTankIdx];
    if (specTankImg) {
      specTankImg.src = tk.img;
      specTankImg.alt = `Preview tank ${tk.name}`;
    }
    if (specTankTitle) specTankTitle.textContent = tk.name;
    if (specTankRole) specTankRole.textContent = tk.role;
    if (specTankHp) specTankHp.textContent = `${tk.hp} HP`;
    if (hudTankName) hudTankName.textContent = `${tk.name.toUpperCase()} · HP ${tk.hp} / 200-300 ONLINE`;
  }

  if (angleSlider && angleVal) {
    angleSlider.addEventListener("input", () => {
      angleDeg = Number(angleSlider.value);
      angleVal.textContent = `${angleDeg}°`;
      drawRange();
    });
  }

  if (powerSlider && powerVal) {
    powerSlider.addEventListener("input", () => {
      powerPct = Number(powerSlider.value);
      powerVal.textContent = `${powerPct}%`;
      drawRange();
    });
  }

  if (fireBtn) {
    fireBtn.addEventListener("click", fireTestShot);
  }

  if (rangeCanvas) {
    let dragging = false;
    const aimFromPointer = (ev) => {
      const rect = rangeCanvas.getBoundingClientRect();
      const cx = ((ev.clientX - rect.left) / rect.width) * W;
      const cy = ((ev.clientY - rect.top) / rect.height) * H;
      const origin = getMuzzleOrigin();
      const dx = Math.max(20, cx - origin.tankX);
      const dy = Math.max(10, origin.tankY - 26 - cy);
      const deg = Math.round(Math.max(15, Math.min(75, (Math.atan2(dy, dx) * 180) / Math.PI)));
      const pwr = Math.round(Math.max(35, Math.min(100, (Math.hypot(dx, dy) / (W * 0.55)) * 100)));
      angleDeg = deg;
      powerPct = pwr;
      if (angleSlider) angleSlider.value = String(deg);
      if (angleVal) angleVal.textContent = `${deg}°`;
      if (powerSlider) powerSlider.value = String(pwr);
      if (powerVal) powerVal.textContent = `${pwr}%`;
      drawRange();
    };
    rangeCanvas.addEventListener("pointerdown", (ev) => {
      dragging = true;
      rangeCanvas.setPointerCapture(ev.pointerId);
      aimFromPointer(ev);
    });
    rangeCanvas.addEventListener("pointermove", (ev) => {
      if (dragging) aimFromPointer(ev);
    });
    rangeCanvas.addEventListener("pointerup", () => {
      if (dragging) {
        dragging = false;
        fireTestShot();
      }
    });
  }

  renderMapSelector();
  renderTankPicker();
  updateTankSheet();
  drawRange();

  // ------------------------------------------------------- Live Lobby Radar
  const navDot = document.getElementById("nav-relay-dot");
  const navText = document.getElementById("nav-relay-text");
  const heroRooms = document.getElementById("hero-rooms-count");
  const heroClients = document.getElementById("hero-clients-count");
  const lobbyStatusVal = document.getElementById("lobby-status-val");
  const lobbyUptimeVal = document.getElementById("lobby-uptime-val");
  const lobbyRoomsVal = document.getElementById("lobby-rooms-val");
  const lobbyClientsVal = document.getElementById("lobby-clients-val");
  const lobbySyncNote = document.getElementById("lobby-sync-note");
  const roomsTable = document.getElementById("rooms-table");
  const roomsTbody = document.getElementById("rooms-tbody");
  const roomsEmpty = document.getElementById("rooms-empty");
  const roomsEmptyTitle = document.getElementById("rooms-empty-title");
  const roomsEmptyDesc = document.getElementById("rooms-empty-desc");
  const refreshBtn = document.getElementById("refresh-rooms-btn");
  const filterTabs = document.querySelectorAll(".filter-tab");

  let activeFilter = "ALL";
  let cachedRooms = [];

  function formatUptime(sec) {
    const s = Math.max(0, Number(sec) || 0);
    const d = Math.floor(s / 86400);
    const h = Math.floor((s % 86400) / 3600);
    const m = Math.floor((s % 3600) / 60);
    if (d > 0) return `${d}h ${h}j ${m}m`;
    if (h > 0) return `${h}j ${m}m`;
    return `${m}m ${s % 60}d`;
  }

  function escapeHtml(str) {
    return String(str ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function renderRooms() {
    if (!roomsTable || !roomsTbody || !roomsEmpty) return;
    const filtered = cachedRooms.filter((r) => {
      if (activeFilter === "ALL") return true;
      return String(r.state || "").toUpperCase() === activeFilter;
    });

    if (filtered.length === 0) {
      roomsTable.hidden = true;
      roomsEmpty.hidden = false;
      if (cachedRooms.length === 0) {
        if (roomsEmptyTitle) roomsEmptyTitle.textContent = "Belum ada room online yang terbuka saat ini.";
        if (roomsEmptyDesc) {
          roomsEmptyDesc.innerHTML =
            "Jalankan Meriam Api di Android atau Windows, masuk ke menu <strong>Online Battle → Buat Room</strong>, maka room kamu akan langsung terdaftar otomatis di radar ini.";
        }
      } else {
        if (roomsEmptyTitle) roomsEmptyTitle.textContent = "Tidak ada room yang cocok dengan filter ini.";
        if (roomsEmptyDesc) roomsEmptyDesc.textContent = "Pilih tab Semua untuk melihat seluruh room yang sedang aktif.";
      }
      return;
    }

    roomsTable.hidden = false;
    roomsEmpty.hidden = true;
    roomsTbody.innerHTML = filtered
      .map((r) => {
        const map = MAPS[Number(r.map)] || MAPS[0];
        const isBattle = String(r.state).toUpperCase() === "BATTLE";
        const isPrivate = String(r.type).toUpperCase() === "PRIVATE";
        const title = r.name && String(r.name).trim() ? r.name : `${map.name} DUEL`;
        const code = String(r.code || "");
        return `
          <tr>
            <td>
              <div class="room-map-cell">
                <img class="room-map-thumb" src="${map.img}" alt="${escapeHtml(map.name)}" loading="lazy">
                <span>${escapeHtml(map.name)}</span>
              </div>
            </td>
            <td>
              <span class="room-name-line">${escapeHtml(title)}${isPrivate ? " · PIN" : ""}</span>
              <span class="room-code-line mono">${escapeHtml(code)}</span>
            </td>
            <td>
              <span class="status-badge ${isBattle ? "status-battle" : "status-waiting"}">
                ${isBattle ? "BERTARUNG" : "MENUNGGU"}
              </span>
            </td>
            <td class="mono">${Number(r.players || 1)}/2 · ${Number(r.spectators || 0)}/5 tonton</td>
            <td class="mono">${Number(r.hp || 200)} HP</td>
            <td>
              <button class="btn-copy-code mono" type="button" data-copy="${escapeHtml(code)}">Salin Kode</button>
            </td>
          </tr>`;
      })
      .join("");

    roomsTbody.querySelectorAll("[data-copy]").forEach((btn) => {
      btn.addEventListener("click", async () => {
        const code = btn.getAttribute("data-copy") || "";
        try {
          await navigator.clipboard.writeText(code);
          showToast(`Kode room ${code} disalin — tempel di Online Battle`);
        } catch {
          showToast(`Kode room: ${code}`);
        }
      });
    });
  }

  async function syncServerData(manual = false) {
    if (refreshBtn && manual) refreshBtn.disabled = true;
    try {
      const [hRes, rRes] = await Promise.all([
        fetch("/health", { cache: "no-store" }),
        fetch("/api/rooms", { cache: "no-store" }),
      ]);
      if (!hRes.ok || !rRes.ok) throw new Error("HTTP error");
      const health = await hRes.json();
      const roomsPayload = await rRes.json();

      const roomsCount = Number(health.rooms ?? 0);
      const clientsCount = Number(health.clients ?? 0);
      cachedRooms = Array.isArray(roomsPayload.rooms) ? roomsPayload.rooms : [];

      if (navDot) {
        navDot.classList.add("is-online");
        navDot.classList.remove("is-offline");
      }
      if (navText) navText.textContent = `Online · ${roomsCount} room`;
      if (heroRooms) heroRooms.textContent = String(roomsCount);
      if (heroClients) heroClients.textContent = String(clientsCount);

      if (lobbyStatusVal) {
        lobbyStatusVal.textContent = "Aktif (WSS)";
        lobbyStatusVal.className = "tbar-value is-online";
      }
      if (lobbyUptimeVal) lobbyUptimeVal.textContent = formatUptime(health.uptime_sec);
      if (lobbyRoomsVal) lobbyRoomsVal.textContent = String(roomsCount);
      if (lobbyClientsVal) lobbyClientsVal.textContent = String(clientsCount);
      if (lobbySyncNote) {
        const now = new Date();
        const hh = String(now.getHours()).padStart(2, "0");
        const mm = String(now.getMinutes()).padStart(2, "0");
        const ss = String(now.getSeconds()).padStart(2, "0");
        lobbySyncNote.textContent = `Diperbarui ${hh}:${mm}:${ss}`;
      }

      renderRooms();
    } catch {
      if (navDot) {
        navDot.classList.remove("is-online");
        navDot.classList.add("is-offline");
      }
      if (navText) navText.textContent = "Server tidak merespons";
      if (lobbyStatusVal) {
        lobbyStatusVal.textContent = "Gangguan koneksi";
        lobbyStatusVal.className = "tbar-value is-offline";
      }
      if (lobbySyncNote) lobbySyncNote.textContent = "Gagal memuat data — klik Muat Ulang";
    } finally {
      if (refreshBtn && manual) refreshBtn.disabled = false;
    }
  }

  filterTabs.forEach((tab) => {
    tab.addEventListener("click", () => {
      activeFilter = tab.getAttribute("data-filter") || "ALL";
      filterTabs.forEach((t) => {
        const active = t === tab;
        t.classList.toggle("is-active", active);
        t.setAttribute("aria-selected", active ? "true" : "false");
      });
      renderRooms();
    });
  });

  if (refreshBtn) {
    refreshBtn.addEventListener("click", () => syncServerData(true));
  }

  syncServerData(false);
  setInterval(() => {
    if (!document.hidden) syncServerData(false);
  }, 6000);

  // ------------------------------------------------------- Platform Install Tabs
  const platformTabs = document.querySelectorAll(".platform-tab");
  const panelAndroid = document.getElementById("panel-android");
  const panelWindows = document.getElementById("panel-windows");

  function selectPlatform(platform) {
    platformTabs.forEach((tab) => {
      const active = tab.getAttribute("data-platform") === platform;
      tab.classList.toggle("is-active", active);
      tab.setAttribute("aria-selected", active ? "true" : "false");
    });
    if (panelAndroid) panelAndroid.hidden = platform !== "android";
    if (panelWindows) panelWindows.hidden = platform !== "windows";
  }

  platformTabs.forEach((tab) => {
    tab.addEventListener("click", () => {
      selectPlatform(tab.getAttribute("data-platform") || "android");
    });
  });

  if (/Windows/i.test(navigator.userAgent)) {
    selectPlatform("windows");
  }
})();
