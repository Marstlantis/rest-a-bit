# 歇哈嘛角色素材

## 肩颈跟练图

现有的 [八张静态 WebP](../Sources/RestABit/Assets/ShoulderGuide/) 是已裁好的发布素材，每张 340 × 340。狐狸姿势参考了提供的办公室肩颈拉伸图，动作名称、箭头和计时以应用内实际顺序为准。当前工作区保存的是成品切图，生成时的原始大图未随项目保存。

| 动作 | PNG 文件名 |
| --- | --- |
| 脊柱热身 | `warmup.png` |
| 手肘画圈 | `elbowCircles.png` |
| 颈部侧弯 | `sideBend.png` |
| 颈部前屈 | `neckFlexion.png` |
| 颈部后仰 | `neckExtension.png` |
| 简化牛面式 | `cowFace.png` |
| 动态夹肘 | `elbowPulldown.png` |
| 手肘开合 | `elbowOpenClose.png` |

重绘时，将狐狸和引导箭头放在同一张方形透明 PNG 上，保持角色大小、基线和四周留白一致。把八个文件放在同一目录，用 `cwebp` 生成新的候选资源目录。

```sh
python3 script/prepare_art.py --shoulder-guide-from /path/to/pngs /path/to/new-shoulder-guide
```

命令验证八张输入并写入一个新目录。对照现有图逐张检查箭头方向和动作，再替换对应的 WebP，运行界面探针检查八张图均能渲染，以及侧弯和牛面式能按时换侧。

## 狐狸入场

用内置 ImageGen 为四边入场生成两张独立的透明原画，再用 `script/prepare_art.py` 裁切为对齐脚底和躯干的 12 张姿态图。运行时由 Core Animation 播放动作序列与位移，逐帧绘画、插值和退出时机可以独立调节。

- [主要姿态](Art/primary.png) 包含探头、伸展跑姿、收腿跑姿、急停、抬头、趴下。
- [补充姿态](Art/gestures.png) 包含站定、回头、伏下、迈步、伸懒腰、落地。
- 休息进度条使用 `Assets/ProgressFox` 中单独压缩的 84 像素宽 WebP。运行 `python3 script/prepare_art.py --progress-fox-only` 可从现有姿态单独重建。

## 原画提示词

以下提示词中的产品名已按现名整理。

### 主要姿态

> Use case: illustration-story. Asset: animation key poses for a polished native Mac eye-break reminder named Rest a Bit. Generate a PNG character sprite sheet with genuine alpha transparency, landscape 3 columns by 2 rows, six cells of exactly equal size and generous transparent gutters. The very same small red fox in every cell, consistently facing screen RIGHT unless a gesture specifically looks upward. Original contemporary editorial illustration, handmade gouache / risograph shading kept within clean crisp shapes, deep terracotta burnt orange coat, dark ink ear tips and tiny socks, creamy warm ivory cheeks/chest/tail tip. Simple silhouette with big triangular ears, short legs, and an expressive tall fluffy curved tail sweeping to the LEFT; anatomically convincing four-leg quadruped, adult proportions simplified, gentle clever eyes, no exaggerated cartoon grin. Slight 3/4 side view. Uniform apparent character scale, markings, line width and lighting across poses. Each cell shows the full fox with no cropping, no background, no props or ground shadows, no text, no labels, no lines. Grid in reading order: (1) low crouch anticipating a dash, ears pricked, head low nose pointing forward, legs mostly tucked; (2) run stride stretched, right-facing, front and back legs reaching in opposite directions, body lifted; (3) run stride gathered, all legs under its belly, length and size matching pose 2; (4) dramatic but gentle braking, front paws planted ahead, body low and tail rising; (5) standing calmly looking upward to the right, short legs firmly planted, tail swept to left; (6) lying down peacefully, eyes closed, nose resting near forepaws, fluffy tail curling along left side. Keep the character spacious within each cell, perfectly separate disconnected silhouettes, and fully transparent pixels around each artwork. No written content.

### 补充姿态

以上一张图作为角色一致性参考。

> Use case: identity-preserve. Asset: second transparent PNG sprite sheet, matching exactly the fox and textured small editorial illustration style in the reference sheet. Preserve the same burnt terracotta coat, ivory bib and tail tip, soot socks, gentle amber eye, side view and scale. Create exactly six separate full-body poses in a regular landscape 3 columns × 2 rows grid with clear gutters. Face right and keep tail on left unless required by the gesture. Reading order (top left to bottom right): 1 alert standing fox, head at neutral height facing right; 2 the same alert stance and same body placement, but turning head to glance backward toward its tail; 3 the same fox midway from standing to lying down with both elbows lowering and head tilted downward; 4 unhurried prancing step, one front paw lifted, rear feet planted; 5 front paws forward in an exaggerated natural quadruped stretch, rump raised, body facing right, with closed contented eyes; 6 a small fox leaping with front feet reached down and right toward a landing, ears back a little. No labels, text, props, ground, background, borders or shadows. Genuine alpha transparency around each of the six drawings. Match the source art markings, brushwork and palette.

## 眨眼提醒

用内置 ImageGen 基于主要姿态绘制 [眨眼姿态](Art/blink.png)，再用同一裁切脚本生成 6 张对齐的姿态。睁眼、半闭、闭眼按两组节奏切换，起跳、停留与收尾的位移由 Core Animation 插值。

> Use case: identity-preserve. Asset for Rest a Bit macOS blink reminder: a genuine RGBA character sprite sheet. Use the attached sheet as the fox's exact style reference, preserving the same painterly contemporary gouache/riso grain, vivid terracotta fur, deep cocoa ear tips and paws, ivory chin, bib and tail tip, natural calm demeanor. New head-on front-facing pose of this same fox, sitting centered on its haunches with two front paws, triangular ears and its recognizable large tail sweeping to screen left. Feet planted. The same front view in exactly three landscape columns and two rows, all six individual characters centered within equal size cells, fully separate with generous transparent gutters, identical lighting, scale and anchor. Top row: (1) relaxed eyes open, looking forward, (2) same exact pose and face with eyes half closed, (3) same exact seated body and face with gently closed eyes, clear elegant lid strokes. Literally hold all other body marks and silhouette as still and identical as possible between the three top poses, like frame-by-frame drawn blink animation. Bottom row: (4) crouched low just before a gentle little hop, (5) suspended at the top of a little hop with the paws tucked together, (6) landing softly with bent paws and slight squash. Front-facing remains vital. Transparent alpha background, without floor, dropshadows, floor reflections, gradients, outline glows, symbols, letters, guides or grids. All six drawings should be entirely contained and preserve the original character's adult anatomy and painterly finish.

## 全屏休息插画

用内置 ImageGen 分别绘制远山、湖畔和松林。原画保存在 [Art/Scenes](Art/Scenes/) 文件夹，应用内使用预先缩小的 1152 × 768 高质量 WebP，以减少全屏休息时的位图内存。运行 `python3 script/prepare_art.py --scenes-only` 可单独重建这三张插画。画面上方保留浅色天空供标题和提示文字使用。

### 远山

> Use case: illustration-story. A 3:2 landscape wallpaper for the fullscreen eye-rest screen of a polished macOS app. Original landscape, not a depiction of any specific place or existing art. Soft contemporary editorial gouache on warm fine-grain paper, simple clean hand-painted silhouettes and subtle drybrush grain, restrained contrast, atmospheric layers, broad shapes, no black lines, mature and understated. The TOP TWO THIRDS and precise center are uncluttered soft warm ivory sky, nearly uniform, suitable as the background for legible dark UI typography. The scene and texture collect in the BOTTOM 43% and along the far sides, gentle foreground silhouettes and airy distant horizon. Do not draw any type, UI or frames, no characters or animals, no sun disc, no sharp contrast, no busy little marks. Landscape format, artwork goes flush to the edges. Subject: rolling low apricot and dusty olive foothills, flat fields with a small footpath winding toward a pale distant saddle near the right and a few tiny sparse cypress silhouettes clustered very low on the far left. The layered colors are warm off-white, muted wheat, terracotta haze, olive grey and warm clay, end of a quiet afternoon.

### 湖畔

> Use case: illustration-story. A 3:2 landscape wallpaper for the fullscreen eye-rest screen of a polished macOS app. Original landscape, not a depiction of any specific place or existing art. Soft contemporary editorial gouache on warm fine-grain paper, simple clean hand-painted silhouettes and subtle drybrush grain, restrained contrast, atmospheric layers, broad shapes, no black lines, mature and understated. The TOP TWO THIRDS and precise center are uncluttered soft warm ivory sky, nearly uniform, suitable as the background for legible dark UI typography. The scene and texture collect in the BOTTOM 43% and along the far sides, gentle foreground silhouettes and airy distant horizon. Do not draw any type, UI or frames, no characters or animals, no sun disc, no sharp contrast, no busy little marks. Landscape format, artwork goes flush to the edges. Subject: a still lakeshore in very early morning, muted dusty teal and silver sage bands of water, soft hazy mountains receding on the lower horizon and a few very minimal distant reeds at the far right margin. High-key warm ivory sky on top; no strong reflection, calming pale silver blue, eucalyptus and a tiny warm apricot at waterline.

### 松林

> Use case: illustration-story. A 3:2 landscape wallpaper for the fullscreen eye-rest screen of a polished macOS app. Original landscape, not a depiction of any specific place or existing art. Soft contemporary editorial gouache on warm fine-grain paper, simple clean hand-painted silhouettes and subtle drybrush grain, restrained contrast, atmospheric layers, broad shapes, no black lines, mature and understated. The TOP TWO THIRDS and precise center are uncluttered soft warm ivory sky, nearly uniform, suitable as the background for legible dark UI typography. The scene and texture collect in the BOTTOM 43% and along the far sides, gentle foreground silhouettes and airy distant horizon. Do not draw any type, UI or frames, no characters or animals, no sun disc, no sharp contrast, no busy little marks. Landscape format, artwork goes flush to the edges. Subject: The open vista of a misty pine grove with a few elegant wispy charcoal-sage pine silhouettes only low at extreme left and right, a dusty moss meadow and pale mountains beyond. A subtle trail just in the bottom right foreground. Muted slate spruce, faded moss, and pale cream, with the very open center and top of the entire frame quiet.

## 上下入场跑姿

在内置 ImageGen 中以原画和眨眼姿态为角色参考，绘制 [正面与背面的八张步态](Art/forward.png)。切图分别对齐躯干，并保留腾空帧的抬脚高度。

> Create one original 4-column by 2-row animation sprite sheet with genuine transparent alpha for Rest a Bit’s macOS reminder. Use supplied original fox art as an identity and brushwork reference: same adult gentle red fox, handmade finely grained matte gouache, burnt terracotta coat, pale ivory bib and tail tip, cocoa paws and ears. The first row is a fox running DIRECTLY TOWARD the viewer and stopping, a front-on view in every frame. The second row is the same fox running DIRECTLY AWAY from the viewer and stopping, a rear view, ears and back of head, no eyes/nose visible during the 3 running frames. This is not two mirrored sideways runs. Precisely 8 full-body separate poses within a rigid 4×2 invisible grid, generous transparent gutters on all sides; same scale and stable torso center, paws anchored to the lower baseline, crisp silhouette, no labels or props. Top row: A front view right paw forward, B front view gathered spring with front paws bent, C front view left paw forward, D front view settled on four paws looking gently ahead. Bottom row: A rear view left hind paw pushes, B rear view raised with both hind paws gathered, C rear view right hind paw pushes, D rear view standing still glancing slightly over shoulder while rump and feet stay put. Cream tail tip consistently visible, tail center line not drastically shifting between frames. Straight-on perspective, like a hand-drawn gait study, camera slightly above chest so fore- or hind paws read clearly. All cells empty transparent background; no shadow, horizon, drop shadow, glow, dust, grid or decorations.

### 下边入场停稳后的回头

在内置 ImageGen 中绘制 [回头的三张过渡姿势](Art/rear-turn.png)，按背面停稳帧的身高统一缩放与对齐。

> Create one original THREE-column ONE-row animation sprite sheet with genuine transparent background for Rest a Bit. Use the supplied sheets as exact identity and pose references. The animation starts with the adult red fox standing viewed directly from BEHIND, facing up the screen, then the fox turns its shoulders and head over its right shoulder to look warmly back at the viewer. All three cells are continuous follow-through poses after the existing rear-standing frame shown bottom right in reference one. Same warm terracotta fur, slightly rough handmade matte gouache, ivory white bib and tail tip, dark cocoa paws/ear tips, grounded stance. Each pose fully visible with an ample transparent gutter. Use a grid of exactly THREE equal-width cells left to right, no labels. A: body still mostly rear-facing, head turned ninety degrees to show a clear side profile and one eye. B: hind paws planted, body rotated partway toward the camera, one front paw pivots, both gentle amber eyes now becoming visible, white chest appearing. C: the fox finishes turning to face the viewer in a confident, grounded THREE-QUARTER front-facing stance, both open friendly eyes and cream bib clearly visible, all four feet on the same baseline. The settled expression should look like the animal glanced back after dashing away, natural and gentle. Keep fox head height, body scale, line weight, fur texture and tail mass consistent across the three drawings. Tail continues naturally from left toward back and remains visible. Frame registration matters. No text, badge, floor shadows or environmental objects.

透明背景修整同样使用内置 ImageGen。

> Clean the alpha transparency of the supplied 3-cell gouache fox turn-around sprite sheet for shipping as a macOS sprite. Preserve the exact character drawings, three poses, linework, colors, relative pixel positions and uniform cell spacing. Change only the background and subtle halo underneath or around the foxes. Treat the image as three separate sharp sticker cutouts. Pixels outside each clearly bounded fur and paws silhouette must have alpha=0, not whitened, gray, faint semitransparent haze, fading paper, glow, shadow, or a rectangular background. Keep inner pale ivory fur fully opaque even wherever light. Hard clean but antialiased fur edges, exact transparent alpha of the negative space between the three poses. Same wide 3-column 1-row composition.

## App 图标和喝水提醒

内置 ImageGen 绘制 [闭眼狐狸 App 图标](Art/app-icon.png)、[溪边背景](Art/pond.png) 和[喝水姿态](Art/drink.png)。运行 `swift script/draw_icon.swift Support/Art/app-icon.png Support/RestABit.icns` 可重建图标，`script/prepare_art.py` 用于喝水资源。

### 闭眼狐狸图标

> Create one original finished macOS application icon for “歇哈嘛 / Rest a Bit”, a screen break and blinking reminder with a friendly red fox. Use the supplied gouache fox as the exact character design reference. Center a FRONT HEAD close-up in a single Apple-style rounded square tile, terracotta fox with two big ears and cream cheek shapes, both eyes gently closed with a little contented curved line, natural small nose. One recognizable cream-tipped tail curling in from the lower left can cradle the chin, leaving breathing room. Design should immediately read as a fox taking a moment. Refined hand-painted gouache grain within the fox only, uncluttered use of shape and negative space, strong silhouette readable at 16px. Tile in deep warm brick / burnt sienna with a subtle edge and gentle grading, luminous apricot and cream fox distinct from the background. Frontal, almost symmetrical silhouette, slight playful tilt only. Exactly one square tile in center of the canvas, 10% transparent margin around its bounds, true RGBA alpha outside rounded edges, no cast shadow, no drop shadow, no outlines outside tile, no text, no lettering, no sparkles, no accessories, no mockup.

### 溪边背景

> Create production transparent scenery sprite for a quiet app called Rest a Bit. One single isolated wide miniature slice of a woodland brook, a gouache illustration with dusty teal water and muted dry moss bank and very few grass blades and smooth stones. Side elevation with a shallow top view of the water. Composed as an isolated horizontal low island, 3:1 wide composition, deliberate clear negative space at top. LEFT half is flat soft earth/grass bank with clear stable horizontal upper silhouette at the baseline for a small fox to walk on; RIGHT half is a small oval blue-green pool at the fox's mouth level from the left, soft ink-blue reflections and 2–3 discreet ripples. Keep the strong silhouette low and and broad. Fine-grained dry brushed matte editorial gouache. Pale celadon, sage, fog teal, sand clay. True alpha zero outside the island, no blurred paper background, no glow, no rectangle, no fox, no characters, no text, no drop shadow or scenery behind. Match supplied illustration's gentle paper-grain rendering.

### 喝水姿态

> Use the attached original terracotta red fox sprite sheet as an exact character/style reference. Make a shipping 3-column ONE-row transparent animation sprite sheet for a quiet fox drinking animation: keep the animal facing RIGHT, consistent exact body length and the planted hind and fore paws on a shared ground baseline. Same ivory bib/tail tip, burnt orange gouache and deep cocoa feet, gentle look. Three separate equal-width cells with ample transparent gutters. A: the fox lowers its front shoulders and lowers the head to its paws, muzzle pointing forward right and close to the ground, showing a small stretch. B: fox has its muzzle lowered almost to the ground and forward right, a peaceful drinking pose, supports itself on all paws with tiny gentle head angle, no visible object or water. C: same animal in the same planted position, head raised a little, soft closed eyes as it swallows. A naturally transitions to B, then back toward C. Framing all paw tips and the full tail unchanged in each frame, align torso center, each full fox occupies same scale. Matte fine-grain gouache, sticker silhouette, crisp true alpha outside the fox, no gray semi-transparent backdrop, no letters, no grid, no shadows, no water, no environmental objects.

## 居中提肛练习

用内置 ImageGen 绘制坐姿和站姿两张透明原画。狐狸保持同一个姿势，只让尾巴围绕尾根轻轻摆动。每套 29 帧，无损导出为 WebP。两种姿势轮流出现，开场和跟练用同一套轻摆动作。

重新生成素材用 `script/prepare_art.py`，需要 macOS、Swift、FFmpeg 和 WebP 工具 `cwebp`、`img2webp`。狐狸和透明场景使用无损 WebP，原画保存在 `Support/Art`。

林地用内置 ImageGen 单独生成 [pelvic-forest.png](Art/pelvic-forest.png)，中间留空让狐狸站进去。

> Asset type: one transparent 2D environment sprite for a gentle macOS reminder, a very wide, low woodland clearing vignette. Draw only a small irregular strip of mossy forest floor, with softly layered fern fronds, rocks and a few small spruce silhouettes at the far left and far right. Keep the middle half of the image clean transparent sky with only a thin low grassy moss ledge below it, reserved for a separate fox sprite. Place the scene across the lower 60 percent of a landscape canvas; clear margins around all artwork. A ragged painterly bottom silhouette gives a floating forest diorama effect without any solid rectangular or oval background. Desaturated sage, soft moss olive, warm umber stones, slightly golden plants. Traditional textured pencil and gouache children's-book artwork with fine page grain inside the artwork, pleasing at tiny scale. Genuine alpha transparency everywhere outside the cutout. No fox, no animal, no lettering, no sky fill, no visual glow or cast shadow behind the clearing.

### 坐姿轻摇尾 [pelvic-wag-sitting.png](Art/pelvic-wag-sitting.png)

> Paint a fresh original animation key drawing of the small red fox mascot in the reference, for a quiet native macOS relaxation reminder. Match the reference's richly textured colored pencil and gouache, warm rusty orange fur, cream bib and muzzle and tail tip, brown paws, naturally proportioned fox and gently attentive warm eyes. Keep the fox's expression calm and the posture anatomically natural. Full body, facing three-quarter to the right with a soft glance back toward the viewer. Place the head, trunk, and paws in the right 55% of a square image. The entire fluffy tail should extend well into the open left side, with substantial clear space around it so it can swing slightly without touching the head or feet. The tail joins the rump continuously in natural orange fur. Large transparent margins on all sides, genuine alpha background, no ground, no scenery, no glow, no text, no detached details, no motion marks. Pose: the fox sits on its haunches with both front paws relaxed and placed together on an even baseline. The tail rests outward at low height, curling very gently upward at its tip at the far left, clearly separated from the front paws. A serene outdoorsy temperament and a little smile.

### 站姿轻摇尾 [pelvic-wag-standing.png](Art/pelvic-wag-standing.png)

> Paint a fresh original animation key drawing of the small red fox mascot in the reference, for a quiet native macOS relaxation reminder. Match the reference's richly textured colored pencil and gouache, warm rusty orange fur, cream bib and muzzle and tail tip, brown paws, naturally proportioned fox and gently attentive warm eyes. Keep the fox's expression calm and the posture anatomically natural. Full body, facing three-quarter to the right with a soft glance back toward the viewer. Place the head, trunk, and paws in the right 55% of a square image. The entire fluffy tail should extend well into the open left side, with substantial clear space around it so it can swing slightly without touching the head or feet. The tail joins the rump continuously in natural orange fur. Large transparent margins on all sides, genuine alpha background, no ground, no scenery, no glow, no text, no detached details, no motion marks. Pose: the fox stands quietly on its four paws, weight evenly supported, in a relaxed natural alert stance. The tail extends to the left behind the body on a softly rising arc, with the cream tip well clear of the face. Gentle eyes and a calm closed mouth.
