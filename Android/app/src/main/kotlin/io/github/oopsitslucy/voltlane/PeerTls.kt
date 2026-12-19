package io.github.oopsitslucy.voltlane

import org.bouncycastle.tls.*
import org.bouncycastle.tls.crypto.impl.bc.BcTlsCrypto
import java.net.Socket
import java.io.*
import java.security.SecureRandom
import java.security.MessageDigest

/** The system Apple client fixes TLS 1.2 PSK with AES-128-GCM for pair v1.
 * There is no plaintext or opportunistic downgrade path. */
class PeerTls private constructor(private val protocol:TlsProtocol):Closeable{
    private val input=DataInputStream(protocol.inputStream)
    private val output=DataOutputStream(protocol.outputStream)
    @Synchronized fun send(bytes:ByteArray){
        require(bytes.size in 1..32768)
        output.writeInt(bytes.size);output.write(bytes);output.flush()
    }
    fun receive():ByteArray{
        val n=input.readInt()
        require(n in 1..32768)
        return ByteArray(n).also{input.readFully(it)}
    }
    override fun close(){runCatching{protocol.close()}}
    companion object{
        private val id="VoltLane-Preferences/1".toByteArray()
        private const val suite=CipherSuite.TLS_PSK_WITH_AES_128_GCM_SHA256
        fun open(s:Socket,psk:ByteArray,host:Boolean):PeerTls{
            require(psk.size==32)
            val crypto=BcTlsCrypto(SecureRandom())
            s.soTimeout=12000
            s.tcpNoDelay=true;s.keepAlive=true
            val stream=if(host){
                val lookup=object:TlsPSKIdentityManager{
                    override fun getHint():ByteArray?=null
                    override fun getPSK(label:ByteArray):ByteArray?=if(MessageDigest.isEqual(label,id))psk.copyOf()else null
                }
                val server=object:PSKTlsServer(crypto,lookup){
                    override fun getSupportedVersions()=arrayOf(ProtocolVersion.TLSv12)
                    override fun getSupportedCipherSuites()=intArrayOf(suite)
                }
                TlsServerProtocol(s.getInputStream(),s.getOutputStream()).also{it.accept(server)}
            }else{
                val client=object:PSKTlsClient(crypto,id,psk.copyOf()){
                    override fun getSupportedVersions()=arrayOf(ProtocolVersion.TLSv12)
                    override fun getSupportedCipherSuites()=intArrayOf(suite)
                }
                TlsClientProtocol(s.getInputStream(),s.getOutputStream()).also{it.connect(client)}
            }
            return PeerTls(stream)
        }
    }
}
