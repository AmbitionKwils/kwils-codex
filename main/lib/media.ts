export const media = {
  heroVideo: "",
  heroPoster: "/media/launch/dark-court-athlete.jpg",
  heroClip: "/media/launch/court-rally-player.jpg",
  brandFilmVideo: "/assets/kwils-hero-film.mp4",
  brandFilmPoster: "/assets/kwils-hero-film-poster.jpg",

  launchMotion: "/media/launch/night-rally-motion.jpg",
  launchPrecision: "/media/launch/ready-shuttle-black.jpg",
  launchTraining: "/media/launch/training-smash-dark.jpg",

  sceneTraining: "/media/launch/court-rally-player.jpg",
  sceneMatch: "/media/star-culture/feng-huang-all-england-2026-arena.jpg",
  sceneHighlight: "/media/web-search/replay-review.jpg",
  appInCourt: "/media/web-search/court-app-entry.jpg",
  beforeMatchRaw: "/media/star-culture/shi-yuqi-all-england-2026-wide.jpg",
  afterHighlightFrame: "/media/star-culture/huang-dongping-all-england-2026-action.jpg",

  featureSmartRecording: "/media/web-search/smart-capture-action.jpg",
  featureAIHighlight: "/media/star-culture/shi-yuqi-all-england-2026-defense.jpg",
  featureCloudLibrary: "/media/web-search/cloud-library-training.jpg",
  featureCommunity: "/media/web-search/community-high-five.jpg",
  aiTimelineFrame: "/media/star-culture/shi-yuqi-all-england-2026-matchpoint.jpg",

  hardwareVision: "/media/web-search/court-vision-focus.jpg",

  communityHighlight: "/media/star-culture/wang-zhiyi-yog-2018-overhead.jpg",
  communityTraining: "/media/launch/training-woman-wide.jpg",
  communityMatchup: "/media/star-culture/chen-yufei-match-detail.jpg",
  communityGear: "/media/launch/club-racket-detail.jpg",

  audiencePlayer: "/media/star-culture/feng-yanzhe-all-england-2026-action.jpg",
  audienceCampus: "/media/web-search/campus-club-team.jpg",
  audienceGym: "/media/web-search/gym-training-session.jpg",
  audienceTournament: "/media/star-culture/feng-huang-all-england-2026-court.jpg",

  partnershipGym: "/media/web-search/gym-court-training.jpg",
  partnershipTournament: "/media/star-culture/shi-yuqi-all-england-2026-focus.jpg",
  partnershipCampus: "/media/web-search/campus-team-rackets.jpg",
  partnershipBrand: "/media/web-search/gear-racket-detail.jpg"
} as const;

export const realSceneMedia = [
  {
    title: "高水平训练",
    description: "步法、多球、起跳杀球和防守转换，都能被完整记录。",
    src: media.sceneTraining,
    label: "Elite Training",
    fallbackVariant: "recording"
  },
  {
    title: "双打对抗",
    description: "网前封压、后场突击、轮转补位，让回合像比赛回放一样清晰。",
    src: media.sceneMatch,
    label: "Doubles Rally",
    fallbackVariant: "match"
  },
  {
    title: "赛后复盘",
    description: "打完球立刻看回合、找高光、和搭档讨论下一拍。",
    src: media.sceneHighlight,
    label: "Replay Culture",
    fallbackVariant: "replay"
  }
] as const;

export const featureMedia = [
  media.featureSmartRecording,
  media.featureAIHighlight,
  media.featureCloudLibrary,
  media.featureCommunity
] as const;

export const communityMedia = [
  media.communityHighlight,
  media.communityTraining,
  media.communityMatchup,
  media.communityGear
] as const;

export const audienceMedia = [
  media.audiencePlayer,
  media.audienceCampus,
  media.audienceGym,
  media.audienceTournament
] as const;

export const partnershipMedia = [
  media.partnershipGym,
  media.partnershipTournament,
  media.partnershipCampus,
  media.partnershipBrand
] as const;
