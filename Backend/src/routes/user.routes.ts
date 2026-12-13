import { Router } from 'express';
import { RecommendationController } from '@controllers/recommendation.controller';
import { UserController } from '@controllers/user.controller';
import { authenticate } from '@middlewares/auth';
import { validate } from '@middlewares/validate';
import { updateProfileSchema, moodCheckInSchema, statsQuerySchema, wrappedQuerySchema } from '@validators/user.validator';
import {
  updatePreferencesSchema,
  logPlayHistorySchema,
  logLikeSchema,
  logDislikeSchema,
  logSkipSchema,
} from '@validators/recommendation.validator';

const router = Router();

router.get('/profile', authenticate, UserController.getProfile);
router.put('/profile', authenticate, validate(updateProfileSchema), UserController.updateProfile);

router.post('/preferences', authenticate, validate(updatePreferencesSchema), RecommendationController.updateUserPreferences);
router.get('/preferences', authenticate, RecommendationController.getUserPreferences);
router.post('/history', authenticate, validate(logPlayHistorySchema), RecommendationController.logPlayHistory);
router.post('/likes', authenticate, validate(logLikeSchema), RecommendationController.logLike);
router.post('/dislikes', authenticate, validate(logDislikeSchema), RecommendationController.logDislike);
router.post('/skip', authenticate, validate(logSkipSchema), RecommendationController.logSkip);

// Monthly listening stats ("Wrapped"): GET /user/stats?month=YYYY-MM (default: this month)
router.get('/stats', authenticate, validate(statsQuerySchema, 'query'), UserController.getStats);
// Year in review: GET /user/wrapped?year=YYYY (default: this year)
router.get('/wrapped', authenticate, validate(wrappedQuerySchema, 'query'), UserController.getWrapped);

// Mood check-in from the home screen; steers recommendations for 3 hours.
router.get('/mood', authenticate, UserController.getMood);
router.post('/mood', authenticate, validate(moodCheckInSchema), UserController.checkInMood);
router.delete('/mood', authenticate, UserController.clearMood);

export default router;
