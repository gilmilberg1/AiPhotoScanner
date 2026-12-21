package local.photosearch.app

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class VideoRankTest {
    @Test fun oneMomentHasNoHandicap() {
        assertEquals(0f, VideoFrames.handicap(1), 0f)
        assertEquals(0f, VideoFrames.handicap(0), 0f)
    }

    @Test fun moreMomentsMeanMoreHandicap() {
        val h4 = VideoFrames.handicap(4)
        val h24 = VideoFrames.handicap(24)
        assertTrue(h4 > 0f)
        assertTrue(h24 > h4)
        // Never more than a few hundredths: a clearly better video still wins.
        assertTrue(h24 < 0.04f)
    }

    @Test fun aPhotoBeatsALongVideoThatIsOnlyAsGood() {
        val video = 0.30f - VideoFrames.handicap(24)
        val (ids, _) = SearchMerge.merge(longArrayOf(1), floatArrayOf(0.30f), longArrayOf(2), floatArrayOf(video), 2)
        assertArrayEquals(longArrayOf(1, 2), ids)
    }
}
