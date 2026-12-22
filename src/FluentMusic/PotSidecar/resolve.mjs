// Signed-in stream resolver for FluentMusic.
//
// The anonymous InnerTube identities are refused on networks YouTube has flagged with
// "Sign in to confirm you're not a bot". This local service pairs a freshly minted
// WebPO token from the bundled token server with the signed-in account's cookies,
// asks YouTube's player for formats, deciphers the signature cipher with YouTube's
// own player script, and returns a player-shaped JSON document with direct URLs.
//
// It listens on loopback only. Cookies are supplied per request by the app and are
// never written to disk or logged.

import http from 'node:http';
import crypto from 'node:crypto';
import { Innertube, Platform, UniversalCache } from 'youtubei.js';

Platform.shim.eval = async (data) => new Function(data.output)();

const HOST = process.env.RESOLVE_HOST || '127.0.0.1';
const PORT = Number(process.env.RESOLVE_PORT || 18081);
const POT_URL = (process.env.POT_URL || `http://127.0.0.1:${process.env.PORT || 18080}`).replace(/\/$/, '');
const FALLBACK_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
const MAX_BODY = 64 * 1024;
const MAX_CACHE = 64;

const resultCache = new Map(); // videoId -> { body, expiresAt }
const sessions = new Map(); // cookie hash -> { innertube, expiresAt }

function log(...args) {
    console.log(new Date().toISOString(), ...args);
}

async function generatePoToken(videoId) {
    let lastError;
    for (let attempt = 0; attempt < 3; attempt++) {
        try {
            const res = await fetch(`${POT_URL}/generate`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
                body: JSON.stringify({ content_binding: videoId }),
                signal: AbortSignal.timeout(60000)
            });
            const text = await res.text();
            if (!res.ok) {
                throw new Error(`token server ${res.status}`);
            }
            const json = JSON.parse(text);
            if (!json?.poToken) throw new Error('token server returned no token');
            return json.poToken;
        } catch (error) {
            lastError = error;
            if (attempt < 2) await new Promise((r) => setTimeout(r, 800 * (attempt + 1)));
        }
    }
    throw lastError;
}

async function sessionFor(cookie) {
    const key = crypto.createHash('sha256').update(cookie).digest('hex');
    const now = Date.now();
    const existing = sessions.get(key);
    if (existing && existing.expiresAt > now) return existing.innertube;
    const innertube = await Innertube.create({
        client_type: 'YTMUSIC',
        cookie,
        cache: new UniversalCache(false)
    });
    if (sessions.size >= 8) sessions.clear();
    sessions.set(key, { innertube, expiresAt: now + 15 * 60 * 1000 });
    return innertube;
}

function range(value) {
    if (!value) return undefined;
    return { start: String(value.start), end: String(value.end) };
}

function mapFormat(f, url) {
    const mapped = {
        itag: f.itag,
        url,
        mimeType: f.mime_type,
        bitrate: f.bitrate,
        averageBitrate: f.average_bitrate,
        width: f.width,
        height: f.height,
        fps: f.fps,
        quality: f.quality,
        qualityLabel: f.quality_label,
        approximateDurationMs: f.approx_duration_ms,
        approxDurationMs: f.approx_duration_ms != null ? String(f.approx_duration_ms) : undefined,
        audioQuality: f.audio_quality,
        audioSampleRate: f.audio_sample_rate != null ? String(f.audio_sample_rate) : undefined,
        audioChannels: f.audio_channels,
        loudnessDb: f.loudness_db,
        initRange: range(f.init_range),
        indexRange: range(f.index_range),
        lastModified: f.last_modified_ms,
    };
    if (f.content_length != null) mapped.contentLength = String(f.content_length);
    if (f.audio_track) mapped.audioTrack = { audioIsDefault: !!f.audio_track.audio_is_default };
    return mapped;
}

async function resolve(videoId, cookie, kind) {
    const started = Date.now();
    const innertube = await sessionFor(cookie);
    const sessionMs = Date.now() - started;

    // Signed-in WEB_REMIX answers without a PO token on this network; asking for one first
    // costs 15-30 s on a cold minter. Only when YouTube insists is a token minted.
    let poToken = null;
    let info = await innertube.getBasicInfo(videoId, { client: 'YTMUSIC' });
    let playerMs = Date.now() - started - sessionMs;
    if ((info.playability_status?.status || '') !== 'OK') {
        const tokenStarted = Date.now();
        poToken = await generatePoToken(videoId);
        info = await innertube.getBasicInfo(videoId, { client: 'YTMUSIC', po_token: poToken });
        playerMs = Date.now() - started - sessionMs;
        log(`needed poToken ${videoId} in ${Date.now() - tokenStarted}ms`);
    }

    const status = info.playability_status?.status || '';
    if (status !== 'OK') {
        const reason = info.playability_status?.reason || '';
        throw new Error(`unplayable: ${status}${reason ? ' ' + reason : ''}`.trim());
    }

    const streaming = info.streaming_data;
    if (!streaming) throw new Error('no streaming data');

    // Only the formats the app can play are worth a player-script eval: audio is AAC/M4A,
    // video is H.264 in MP4. Each decipher re-runs YouTube's player, so skipping VP9/AV1
    // and Opus cuts the resolve time sharply.
    const wanted = (f) => {
        const mime = f.mime_type || '';
        if (mime.startsWith('audio/mp4')) return true;
        if (kind === 'audio') return false;
        return mime.startsWith('video/mp4') && mime.includes('codecs="avc1');
    };

    const formats = [];
    for (const f of streaming.adaptive_formats || []) {
        if (!wanted(f)) continue;
        let base = null;
        try {
            base = await f.decipher(innertube.session.player);
        } catch {
            base = f.url || null;
        }
        if (!base) continue;
        const url = poToken && !/[?&]pot=/.test(base)
            ? `${base}${base.includes('?') ? '&' : '?'}pot=${encodeURIComponent(poToken)}`
            : base;
        formats.push(mapFormat(f, url));
    }
    if (formats.length === 0) throw new Error('no playable formats');
    const decipherMs = Date.now() - started - sessionMs - playerMs;
    log(`timing ${videoId} session=${sessionMs}ms player=${playerMs}ms decipher=${decipherMs}ms token=${poToken ? 'yes' : 'no'}`);

    const expiresAt = streaming.expires ? new Date(streaming.expires).getTime() : Date.now() + 6 * 3600 * 1000;
    const expiresInSeconds = Math.max(60, Math.floor((expiresAt - Date.now()) / 1000));
    const details = info.basic_info || {};
    const userAgent = innertube.session.context?.client?.userAgent || FALLBACK_UA;

    return {
        playabilityStatus: { status: 'OK' },
        userAgent,
        streamingData: { expiresInSeconds, adaptiveFormats: formats },
        videoDetails: {
            videoId,
            title: details.title || '',
            lengthSeconds: String(details.length_seconds ?? details.duration ?? 0),
            isLive: !!details.is_live
        },
        expiresAtEpochMs: expiresAt
    };
}

function send(res, status, body) {
    const text = JSON.stringify(body);
    res.writeHead(status, {
        'Content-Type': 'application/json; charset=utf-8',
        'Content-Length': Buffer.byteLength(text),
        'Cache-Control': 'no-store'
    });
    res.end(text);
}

function readBody(req) {
    return new Promise((resolveBody, rejectBody) => {
        const chunks = [];
        let length = 0;
        req.on('data', (chunk) => {
            length += chunk.length;
            if (length > MAX_BODY) {
                rejectBody(new Error('body too large'));
                req.destroy();
                return;
            }
            chunks.push(chunk);
        });
        req.on('end', () => resolveBody(Buffer.concat(chunks).toString('utf8')));
        req.on('error', rejectBody);
    });
}

function pruneCache() {
    const now = Date.now();
    for (const [key, entry] of resultCache) {
        if (entry.expiresAt <= now) resultCache.delete(key);
    }
    if (resultCache.size > MAX_CACHE) {
        const oldest = [...resultCache.entries()].sort((a, b) => a[1].expiresAt - b[1].expiresAt);
        for (const [key] of oldest.slice(0, resultCache.size - MAX_CACHE)) resultCache.delete(key);
    }
}

function remember(videoId, kind, body) {
    const ttl = Math.max(60000, Math.min(body.expiresAtEpochMs - Date.now() - 10 * 60 * 1000, 5 * 3600 * 1000));
    resultCache.set(`${videoId}|${kind}`, { body, expiresAt: Date.now() + ttl });
    pruneCache();
}

async function handleWarm(req, res) {
    let payload;
    try {
        payload = JSON.parse(await readBody(req));
    } catch {
        return send(res, 400, { error: 'bad request' });
    }
    const cookie = typeof payload?.cookie === 'string' ? payload.cookie.trim() : '';
    const videoId = typeof payload?.videoId === 'string' ? payload.videoId.trim() : '';
    if (!cookie || cookie.length > 32768 || /[\r\n]/.test(cookie)) return send(res, 400, { error: 'sign in required' });

    const started = Date.now();
    try {
        await sessionFor(cookie);
        if (/^[A-Za-z0-9_-]{11}$/.test(videoId)) {
            const cached = resultCache.get(`${videoId}|audio`);
            if (!cached || cached.expiresAt <= Date.now()) {
                const body = await resolve(videoId, cookie, 'audio');
                remember(videoId, 'audio', body);
            }
        }
        log(`warm ready in ${Date.now() - started}ms`);
        return send(res, 200, { ok: true, ms: Date.now() - started });
    } catch (error) {
        log(`warm failed in ${Date.now() - started}ms: ${error?.message || error}`);
        return send(res, 502, { error: String(error?.message || error) });
    }
}

async function handleResolve(req, res) {
    let payload;
    try {
        payload = JSON.parse(await readBody(req));
    } catch {
        return send(res, 400, { error: 'bad request' });
    }
    const videoId = typeof payload?.videoId === 'string' ? payload.videoId.trim() : '';
    const cookie = typeof payload?.cookie === 'string' ? payload.cookie.trim() : '';
    const kind = payload?.kind === 'video' ? 'video' : payload?.kind === 'all' ? 'all' : 'audio';
    if (!/^[A-Za-z0-9_-]{11}$/.test(videoId)) return send(res, 400, { error: 'invalid video id' });
    if (!cookie || cookie.length > 32768 || /[\r\n]/.test(cookie)) return send(res, 400, { error: 'sign in required' });

    const cacheKey = `${videoId}|${kind}`;
    const cached = resultCache.get(cacheKey);
    if (cached && cached.expiresAt > Date.now()) {
        return send(res, 200, cached.body);
    }

    const started = Date.now();
    try {
        const body = await resolve(videoId, cookie, kind);
        remember(videoId, kind, body);
        log(`resolved ${videoId} (${kind}) formats=${body.streamingData.adaptiveFormats.length} in ${Date.now() - started}ms`);
        return send(res, 200, body);
    } catch (error) {
        log(`failed ${videoId} (${kind}) in ${Date.now() - started}ms: ${error?.message || error}`);
        return send(res, 502, { error: String(error?.message || error) });
    }
}

const server = http.createServer((req, res) => {
    if (req.method === 'GET' && req.url === '/health') return send(res, 200, { ok: true });
    if (req.method === 'POST' && req.url === '/warm') {
        handleWarm(req, res).catch((error) => {
            log('warm handler error', error?.message || error);
            try { send(res, 500, { error: 'internal error' }); } catch {}
        });
        return;
    }
    if (req.method === 'POST' && req.url === '/resolve') {
        handleResolve(req, res).catch((error) => {
            log('handler error', error?.message || error);
            try { send(res, 500, { error: 'internal error' }); } catch {}
        });
        return;
    }
    send(res, 404, { error: 'not found' });
});

server.listen(PORT, HOST, () => {
    log(`resolver listening on http://${HOST}:${PORT}`);
});

// Exit with the app: its end of our stdin pipe closes when it quits or crashes.
if (process.env.FM_EXIT_ON_STDIN_EOF === '1') {
    process.stdin.resume();
    process.stdin.on('end', () => process.exit(0));
    process.stdin.on('close', () => process.exit(0));
}
