package id.neotica.minidroid

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

class Fat32FormatterTest {

    @Rule
    @JvmField
    val tempFolder = TemporaryFolder()

    private fun readSector(file: File, sectorIndex: Long): ByteBuffer {
        val bytes = ByteArray(512)
        RandomAccessFile(file, "r").use { raf ->
            raf.seek(sectorIndex * 512L)
            raf.readFully(bytes)
        }
        return ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
    }

    private fun assertValidFat32Image(sizeMb: Int, expectedSectorsPerCluster: Int, label: String) {
        val img = File(tempFolder.root, "sdcard_${sizeMb}.img")
        Fat32Formatter.createFat32Image(img, sizeMb, volumeLabel = label)

        val expectedBytes = sizeMb.toLong() * 1024L * 1024L
        assertEquals("Image size in bytes", expectedBytes, img.length())

        val boot = readSector(img, 0)
        assertEquals(0xEB.toByte(), boot.get(0))
        assertEquals(0x58.toByte(), boot.get(1))
        assertEquals(0x90.toByte(), boot.get(2))
        assertEquals(512.toShort(), boot.getShort(0x0B))
        assertEquals(expectedSectorsPerCluster.toByte(), boot.get(0x0D))
        val reservedSectors = boot.getShort(0x0E).toInt()
        assertEquals(32, reservedSectors)
        assertEquals(2.toByte(), boot.get(0x10))
        assertEquals(0.toShort(), boot.getShort(0x11))
        assertEquals((expectedBytes / 512L).toInt(), boot.getInt(0x20))
        val fatSizeSectors = boot.getInt(0x24)
        assertTrue("FAT size must be positive", fatSizeSectors > 0)
        assertEquals(2, boot.getInt(0x2C)) // rootCluster
        assertEquals(0x55.toByte(), boot.get(0x1FE))
        assertEquals(0xAA.toByte(), boot.get(0x1FF))

        val fsType = ByteArray(8)
        boot.position(0x52)
        boot.get(fsType)
        assertEquals("FAT32   ", String(fsType, Charsets.US_ASCII))

        // Backup boot sector at sector 6 must match sector 0 byte-for-byte
        val backupBoot = readSector(img, 6)
        assertArrayEquals(boot.array(), backupBoot.array())

        // FSInfo sector at sector 1 & backup at sector 7
        val fsInfo = readSector(img, 1)
        assertEquals(0x41615252, fsInfo.getInt(0x000)) // "RRaA"
        assertEquals(0x61417272, fsInfo.getInt(0x1E4)) // "rrAa"
        val freeClusters = fsInfo.getInt(0x1E8)
        assertTrue("FAT32 requires >= 65525 clusters, got $freeClusters", freeClusters >= 65525)
        assertEquals(3, fsInfo.getInt(0x1EC))
        assertEquals(0x55.toByte(), fsInfo.get(0x1FE))
        assertEquals(0xAA.toByte(), fsInfo.get(0x1FF))
        assertArrayEquals(fsInfo.array(), readSector(img, 7).array())

        // Both FAT copies must start with media descriptor + EOC entries
        for (fatStart in listOf(reservedSectors.toLong(), (reservedSectors + fatSizeSectors).toLong())) {
            val fat = readSector(img, fatStart)
            assertEquals(0x0FFFFFF8, fat.getInt(0))
            assertEquals(0x0FFFFFFF, fat.getInt(4))
            assertEquals(0x0FFFFFFF, fat.getInt(8))
        }

        // Root directory volume label entry at dataStartSector
        val dataStartSector = reservedSectors.toLong() + 2L * fatSizeSectors.toLong()
        val rootDir = readSector(img, dataStartSector)
        val paddedLabel = label.uppercase().take(11).padEnd(11, ' ')
        val actualLabel = ByteArray(11)
        rootDir.get(actualLabel)
        assertEquals(paddedLabel, String(actualLabel, Charsets.US_ASCII))
        assertEquals(0x08.toByte(), rootDir.get(11)) // ATTR_VOLUME_ID
    }

    @Test
    fun createsValid256MbFat32Image() {
        assertValidFat32Image(sizeMb = 256, expectedSectorsPerCluster = 4, label = "SDCARD")
    }

    @Test
    fun createsValid512MbFat32ImageWithCustomLabel() {
        assertValidFat32Image(sizeMb = 512, expectedSectorsPerCluster = 8, label = "minidroid")
    }

    @Test
    fun clampsOutOfRangeSizes() {
        val tiny = File(tempFolder.root, "tiny.img")
        Fat32Formatter.createFat32Image(tiny, sizeMb = 16)
        assertEquals(256L * 1024L * 1024L, tiny.length())
    }
}
