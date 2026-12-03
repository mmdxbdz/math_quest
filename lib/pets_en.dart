/// 宠物房是英文区：这里放所有需要念出来的英文名。
/// 键是数据模型里的 id，值是英文名字（同时用来显示和朗读）。
library;

const Map<String, String> kSpeciesEn = {
  'polar': 'Polar bear',
  'cat': 'Cat',
  'dog': 'Dog',
  'rabbit': 'Rabbit',
  'bear': 'Bear',
  'panda': 'Panda',
};

const Map<String, String> kRoomEn = {
  'living': 'Living room',
  'bedroom': 'Bedroom',
  'snow': 'Snow room',
};

const Map<String, String> kSlotEn = {
  'bed': 'Bed',
  'pillow': 'Pillow',
  'appliance': 'Appliance',
  'decor': 'Decor',
};

const Map<String, String> kGiftEn = {
  'bed_basket': 'Basket',
  'bed_sofa': 'Sofa',
  'bed_tent': 'Tent',
  'bed_wood': 'Wooden bed',
  'pil_bear': 'Teddy pillow',
  'pil_cloud': 'Cloud pillow',
  'pil_star': 'Star cushion',
  'pil_heart': 'Heart pillow',
  'ap_tv': 'TV',
  'ap_lamp': 'Lamp',
  'ap_fan': 'Fan',
  'ap_fridge': 'Fridge',
  'ap_tablet': 'Tablet',
  'de_plant': 'Cactus',
  'de_ball': 'Ball',
  'de_balloon': 'Balloon',
  'de_photo': 'Photo frame',
  'de_flower': 'Potted flower',
};

String speciesEn(String id) => kSpeciesEn[id] ?? 'Pet';
String roomEn(String id) => kRoomEn[id] ?? 'Room';
String slotEn(String id) => kSlotEn[id] ?? 'Spot';
String giftEn(String id) => kGiftEn[id] ?? 'Item';
/// 成长阶段（宠物房显示用）
const List<String> kStageEn = ['Baby', 'Walkin''', 'Chubby', 'Plump', 'Super fluffy'];

String stageEn(int stage) => kStageEn[stage.clamp(0, 4)];