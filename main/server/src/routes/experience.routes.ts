import { Router, type Response } from "express";

export function createExperienceRouter(): Router {
  const router = Router();

  router.get("/experience/bootstrap", (_req, res) => {
    sendSuccess(res, {
      source: "server-fixture",
      home: {
        connectedDeviceCount: 2,
        recordingSecondsToday: 5_316,
        caloriesToday: 632,
        matchesToday: 2
      },
      community: {
        topics: ["#反手挑球技巧", "#后场进攻训练", "#双打跑位配合"]
      },
      arena: {
        city: "上海市 浦东新区",
        temperatureCelsius: 24,
        availableVenueCount: 3,
        joinableGameCount: 3
      },
      capture: {
        expectedCameraCount: 3,
        quality: "1080P",
        frameRate: 60,
        aiCapabilities: ["player", "shuttle", "score", "highlight"]
      },
      profile: {
        works: 128,
        followers: 856,
        following: 162,
        likes: 2_600,
        cloudUsedGB: 86.4,
        cloudQuotaGB: 200
      }
    });
  });

  return router;
}

function sendSuccess(res: Response, data: unknown): void {
  res.json({ success: true, data, requestId: res.locals.requestId });
}
