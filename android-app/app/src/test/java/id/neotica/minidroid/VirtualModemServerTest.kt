package id.neotica.minidroid

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VirtualModemServerTest {

    @Test
    fun ignoresNonAtLinesAndHandlesBasicAt() {
        val state = VirtualModemServer.ModemState()
        assertNull(state.handle("HELLO"))
        assertNull(state.handle(""))
        assertEquals("OK", state.handle("AT"))
        assertEquals("+CPIN: READY\rOK", state.handle("AT+CPIN?"))
        assertEquals("+CSQ: 24,99\rOK", state.handle("AT+CSQ"))
    }

    @Test
    fun tracksRadioPowerAndOperatorQueries() {
        val state = VirtualModemServer.ModemState()
        assertEquals("+CFUN: 0\rOK", state.handle("AT+CFUN?"))
        assertEquals("+CME ERROR: 30", state.handle("AT+COPS?"))

        assertEquals("OK", state.handle("AT+CFUN=1"))
        assertEquals("+CFUN: 1\rOK", state.handle("AT+CFUN?"))
        assertEquals("+COPS: 0,2,310260\rOK", state.handle("AT+COPS?"))

        assertEquals("OK", state.handle("AT+COPS=3,0"))
        assertEquals("+COPS: 0,0,\"Android\"\rOK", state.handle("AT+COPS?"))

        val compound = state.handle("AT+COPS=3,0;+COPS?;+COPS=3,1;+COPS?;+COPS=3,2;+COPS?")
        assertEquals(
            "+COPS: 0,0,\"Android\"\r+COPS: 0,1,\"Android\"\r+COPS: 0,2,\"310260\"\rOK",
            compound
        )
    }

    @Test
    fun handlesRegistrationAndPdpContextLifecycle() {
        val state = VirtualModemServer.ModemState()
        assertEquals("OK", state.handle("AT+CREG=2"))
        assertEquals("+CREG: 2,1, \"0000\", \"0000\"\rOK", state.handle("AT+CREG?"))

        assertEquals("OK", state.handle("AT+CGREG=2"))
        assertEquals("+CGREG: 2,1,\"0000\",\"0000\",\"0003\"\rOK", state.handle("AT+CGREG?"))

        assertEquals("OK", state.handle("AT+CGACT?"))
        assertEquals("OK", state.handle("AT+CGDCONT?"))

        assertEquals("OK", state.handle("AT+CGDCONT=1,\"IP\",\"epc.tmobile.com\""))
        assertEquals("+CGACT: 1,1\rOK", state.handle("AT+CGACT?"))
        assertEquals(
            "+CGDCONT: 1,\"IP\",\"epc.tmobile.com\",\"10.0.2.15\",0,0\rOK",
            state.handle("AT+CGDCONT?")
        )
    }

    @Test
    fun formatsNitzTimeOnCmgf0AndHandlesSimFiles() {
        val state = VirtualModemServer.ModemState()
        val nitz = state.handle("AT+CMGF=0") ?: ""
        assertTrue(
            "Expected NITZ %CTZV response ending with OK, got: $nitz",
            Regex("""^%CTZV: \d{2}/\d{2}/\d{2}:\d{2}:\d{2}:\d{2}[+-]\d+:[01]:.+\rOK$""").matches(nitz)
        )

        assertEquals(
            "+CRSM: 144,0,98101430121181157002\rOK",
            state.handle("AT+CRSM=176,12258,0,0,10")
        )
        assertEquals("+CRSM: 148,4\rOK", state.handle("AT+CRSM=176,99999,0,0,1"))
    }
}
