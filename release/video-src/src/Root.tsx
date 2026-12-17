import {Composition} from 'remotion';
import {Launch, TOTAL} from './Launch';
import {Thumbnail} from './Thumbnail';

export const RemotionRoot = () => (
  <>
    <Composition id="Launch" component={Launch} durationInFrames={TOTAL} fps={30} width={1920} height={1080} />
    <Composition id="Thumbnail" component={Thumbnail} durationInFrames={1} fps={30} width={1280} height={720} />
  </>
);
