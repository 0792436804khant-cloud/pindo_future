/* Control center map: wilaya choropleth (Leaflet) + teacher communes. Data comes from #pf-map-data. */
(async () => {
    const D = JSON.parse(document.getElementById('pf-map-data').textContent);
    const map = L.map('pf-map', { zoomSnap: 0.25 }).setView([28.2, 2.6], 5);
    L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
        maxZoom: 12,
        attribution: '&copy; OpenStreetMap contributors · حدود الولايات: geoalgeria (ODbL)',
    }).addTo(map);

    const geo = await (await fetch(D.geojson)).json();
    const palette = ['#eef2ff', '#c7d2fe', '#a5b4fc', '#818cf8', '#6366f1', '#4338ca', '#312e81'];
    let metric = 'teachers';
    const value = (code) => (D[metric] || {})[code] ?? 0;
    const max = () => Math.max(1, ...Object.values(D[metric] || {}));
    const color = (code) => {
        if (metric === 'students' && D.hiddenStudents.includes(code)) return '#e2e8f0';
        const v = value(code);
        if (!v) return '#f8fafc';
        return palette[Math.min(palette.length - 1, Math.ceil((v / max()) * (palette.length - 1)))];
    };
    const label = (code) => {
        if (metric === 'students' && D.hiddenStudents.includes(code)) return 'أقل من ' + D.kMin;
        return value(code);
    };

    const layer = L.geoJSON(geo, {
        style: (f) => ({ fillColor: color(f.properties.code), weight: 1, color: '#64748b', fillOpacity: 0.75 }),
        onEachFeature: (f, l) => l.bindTooltip(() => `${String(f.properties.code).padStart(2, '0')} - ${f.properties.name_ar}<br>${metric === 'teachers' ? 'أساتذة' : 'تلاميذ'}: ${label(f.properties.code)}`, { sticky: true }),
    }).addTo(map);
    map.fitBounds(layer.getBounds(), { padding: [10, 10] });

    const points = L.layerGroup(D.communes.map((c) => L.circleMarker([c.lat, c.lng], {
        radius: Math.min(18, 5 + c.teachers * 2), color: '#be123c', weight: 1, fillColor: '#f43f5e', fillOpacity: 0.8,
    }).bindPopup(`<b>${c.commune}</b> (${c.wilaya})<br>أساتذة: ${c.teachers}<br>${c.subjects.join('، ')}`))).addTo(map);
    document.getElementById('pf-points').addEventListener('change', (e) => e.target.checked ? points.addTo(map) : points.remove());

    const legend = () => {
        const m = max();
        document.getElementById('pf-legend').innerHTML = '<h3>المفتاح</h3>' + palette.slice(1).map((c, i) =>
            `<div><span style="background:${c}"></span>${Math.ceil(m * i / (palette.length - 1)) + (i ? 1 : 0)} – ${Math.ceil(m * (i + 1) / (palette.length - 1))}</div>`).join('')
            + (metric === 'students' ? `<div><span style="background:#e2e8f0"></span>أقل من ${D.kMin} (مخفي)</div>` : '');
        const rows = Object.entries(D[metric] || {}).sort((a, b) => b[1] - a[1]);
        document.getElementById('pf-rank-title').textContent = metric === 'teachers' ? 'الولايات حسب الأساتذة' : 'الولايات حسب التلاميذ';
        document.getElementById('pf-rank').innerHTML = rows.map(([code, n]) =>
            `<div><span>${String(code).padStart(2, '0')} - ${D.names[code] ?? code}</span><b>${n}</b></div>`).join('') || '<p>لا توجد بيانات</p>';
    };
    document.querySelectorAll('[data-metric]').forEach((b) => b.addEventListener('click', () => {
        document.querySelectorAll('[data-metric]').forEach((x) => x.classList.toggle('on', x === b));
        metric = b.dataset.metric;
        layer.setStyle((f) => ({ fillColor: color(f.properties.code), weight: 1, color: '#64748b', fillOpacity: 0.75 }));
        legend();
    }));
    legend();
})();
