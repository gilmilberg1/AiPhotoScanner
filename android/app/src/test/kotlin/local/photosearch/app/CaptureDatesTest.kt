package local.photosearch.app

import java.util.Calendar
import java.util.TimeZone
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CaptureDatesTest {
    private val il = TimeZone.getTimeZone("Asia/Jerusalem")
    private val now = at(2026, 12, 28, 21, 0, 0)

    private fun at(y: Int, mo: Int, d: Int, h: Int, mi: Int, s: Int, tz: TimeZone = il): Long =
        Calendar.getInstance(tz).apply { clear(); set(y, mo - 1, d, h, mi, s) }.timeInMillis

    @Test fun namesWithDateAndTime() {
        assertEquals(at(2023, 10, 15, 12, 34, 56), CaptureDates.fromName("IMG_20231015_123456.jpg", il, now))
        assertEquals(at(2023, 10, 15, 12, 34, 56), CaptureDates.fromName("VID_20231015_123456.mp4", il, now))
        assertEquals(at(2023, 10, 15, 12, 34, 56), CaptureDates.fromName("PXL_20231015_123456789.jpg", il, now))
        assertEquals(at(2023, 10, 15, 12, 34, 56), CaptureDates.fromName("Screenshot_2023-10-15-12-34-56-123_com.whatsapp.jpg", il, now))
        assertEquals(at(2023, 10, 15, 12, 34, 56), CaptureDates.fromName("20231015_123456.jpg", il, now))
    }

    @Test fun whatsappNamesKeepTheDay() {
        assertEquals(at(2021, 3, 7, 12, 0, 0), CaptureDates.fromName("IMG-20210307-WA0012.jpg", il, now))
        assertEquals(at(2021, 3, 7, 12, 0, 0), CaptureDates.fromName("VID-20210307-WA0003.mp4", il, now))
    }

    @Test fun namesWithoutADate() {
        assertNull(CaptureDates.fromName("DSC_0042.JPG", il, now))
        assertNull(CaptureDates.fromName("1697371234567.jpg", il, now))
        assertNull(CaptureDates.fromName("IMG_20231399_000000.jpg", il, now)) // no 99th day
        assertNull(CaptureDates.fromName("IMG_20991015_123456.jpg", il, now)) // the future
    }

    @Test fun exifWithAndWithoutOffset() {
        assertEquals(at(2019, 6, 1, 9, 30, 0), CaptureDates.fromExif("2019:06:01 09:30:00", null, il, now))
        assertEquals(at(2019, 6, 1, 9, 30, 0, TimeZone.getTimeZone("GMT+02:00")), CaptureDates.fromExif("2019:06:01 09:30:00", "+02:00", il, now))
        assertNull(CaptureDates.fromExif("0000:00:00 00:00:00", null, il, now))
        assertNull(CaptureDates.fromExif("    :  :     :  :  ", null, il, now))
        assertNull(CaptureDates.fromExif(null, null, il, now))
    }

    @Test fun videoContainerDate() {
        assertEquals(at(2022, 8, 20, 17, 5, 9, TimeZone.getTimeZone("UTC")), CaptureDates.fromVideo("20220820T170509.000Z", now))
        assertNull(CaptureDates.fromVideo("19040101T000000.000Z", now))
    }

    @Test fun copiedPhotoWithoutAndroidDateUsesInnerDate() {
        val copied = at(2026, 12, 27, 14, 0, 0)
        val inner = at(2019, 6, 1, 9, 30, 0)
        assertEquals(inner, CaptureDates.best(0, copied, copied, "DSC_0042.JPG", inner, now, il))
        // Without anything inside: the name, else the older of the file's times.
        assertEquals(at(2021, 3, 7, 12, 0, 0), CaptureDates.best(0, copied, copied, "IMG-20210307-WA0012.jpg", null, now, il))
        val older = at(2020, 1, 2, 3, 4, 5)
        assertEquals(older, CaptureDates.best(0, copied, older, "DSC_0042.JPG", null, now, il))
    }

    @Test fun androidDateStaysWhenItIsReal() {
        val taken = at(2024, 5, 5, 10, 0, 0)
        val added = at(2026, 12, 27, 14, 0, 0)
        assertEquals(taken, CaptureDates.best(taken, added, added, "IMG_20240505_100000.jpg", at(2024, 5, 5, 10, 0, 0), now, il))
        // A photo taken today: Android's date, the file's times and the inside all agree.
        val today = at(2026, 12, 28, 12, 0, 0)
        assertEquals(today, CaptureDates.best(today, today + 1000, today + 1000, "IMG_20261228_120000.jpg", today, now, il))
    }

    @Test fun androidDateThatIsTheCopyMomentGivesWayToAnOlderName() {
        val copied = at(2026, 12, 27, 14, 0, 0)
        assertEquals(at(2021, 3, 7, 12, 0, 0), CaptureDates.quick(copied, copied, copied, "IMG-20210307-WA0012.jpg", now, il))
        assertEquals(copied, CaptureDates.quick(copied, copied, copied, "DSC_0042.JPG", now, il))
    }
}
