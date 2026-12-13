package com.manugames.geneva

import java.io.BufferedReader
import java.io.InputStream
import java.io.InputStreamReader
import java.net.Inet4Address
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.security.SecureRandom
import kotlin.concurrent.thread

/**
 * The Cast prototype's server (docs/CASTING.md): hands one recording to the Cast receiver on the
 * home network, the way a Cast TV expects to fetch media, by URL. Only GET, only paths under a
 * random token made for this session, only the narration's own files, with byte ranges so the
 * TV can seek. Runs while a Cast session is open.
 */
class AudioServer(private val open: (String) -> Pair<InputStream, Long>?) {
    private val token = ByteArray(16).also { SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(it) }
    private val socket = ServerSocket(0)
    @Volatile private var running = true

    init {
        thread(name = "cast-audio", isDaemon = true) {
            while (running) {
                val client = runCatching { socket.accept() }.getOrNull() ?: break
                thread(isDaemon = true) { runCatching { serve(client) }; runCatching { client.close() } }
            }
        }
    }

    /** The URL the TV can fetch `file` from, or null when the phone has no address on the local network. */
    fun url(file: String): String? = localAddress()?.let { "http://$it:${socket.localPort}/$token/$file.m4a" }

    fun close() {
        running = false
        runCatching { socket.close() }
    }

    private fun serve(client: Socket) {
        val reader = BufferedReader(InputStreamReader(client.getInputStream(), Charsets.US_ASCII))
        val request = reader.readLine() ?: return
        var range: String? = null
        while (true) {
            val line = reader.readLine() ?: break
            if (line.isEmpty()) break
            if (line.startsWith("Range:", ignoreCase = true)) range = line.substringAfter(':').trim()
        }
        val out = client.getOutputStream()
        val parts = request.split(' ')
        val path = parts.getOrNull(1) ?: ""
        val head = parts.firstOrNull() == "HEAD"
        val name = path.removePrefix("/$token/").takeIf { path.startsWith("/$token/") && it.endsWith(".m4a") && '/' !in it }
            ?.removeSuffix(".m4a")
        val opened = if (parts.firstOrNull() in setOf("GET", "HEAD") && name != null) open(name) else null
        if (opened == null) {
            out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
            return
        }
        val (input, length) = opened
        input.use { stream ->
            val (start, end) = range?.removePrefix("bytes=")?.split('-')?.let { (a, b) ->
                val first = a.toLongOrNull() ?: 0L
                first to (b.toLongOrNull() ?: (length - 1)).coerceAtMost(length - 1)
            } ?: (0L to length - 1)
            val partial = range != null
            val header = buildString {
                append(if (partial) "HTTP/1.1 206 Partial Content\r\n" else "HTTP/1.1 200 OK\r\n")
                append("Content-Type: audio/mp4\r\nAccept-Ranges: bytes\r\nAccess-Control-Allow-Origin: *\r\n")
                append("Content-Length: ${end - start + 1}\r\n")
                if (partial) append("Content-Range: bytes $start-$end/$length\r\n")
                append("Connection: close\r\n\r\n")
            }
            out.write(header.toByteArray())
            if (head) return
            stream.skipFully(start)
            val buffer = ByteArray(64 * 1024)
            var left = end - start + 1
            while (left > 0) {
                val n = stream.read(buffer, 0, minOf(buffer.size.toLong(), left).toInt())
                if (n < 0) break
                out.write(buffer, 0, n)
                left -= n
            }
            out.flush()
        }
    }

    private fun InputStream.skipFully(count: Long) {
        var left = count
        while (left > 0) {
            val n = skip(left)
            if (n <= 0) { if (read() < 0) return; left-- } else left -= n
        }
    }

    /** The phone's IPv4 address on the local network (Wi-Fi first). */
    private fun localAddress(): String? = runCatching {
        NetworkInterface.getNetworkInterfaces().toList().filter { it.isUp && !it.isLoopback }
            .sortedByDescending { it.name.startsWith("wlan") }
            .flatMap { it.inetAddresses.toList() }
            .firstOrNull { it is Inet4Address && it.isSiteLocalAddress }?.hostAddress
    }.getOrNull()
}
