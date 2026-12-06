local _, FP = ...

-- Crafted Magic/Mystic wands are exceptions to the weapon/quality yield rules.
-- Their ordinary tooltip can omit the prohibition when viewed by non-enchanters.
local excludedItems = {[11287] = true, [11288] = true, [11289] = true, [11290] = true}
-- BEGIN GENERATED DISENCHANT EXCLUSIONS
-- Forever 1.60.1.71037: 2338 IDs with No Disenchant, Conjured or Cosmetic flags.
-- ItemSparse CSV SHA256: 40a846d609a35d6fa4df63dfe0fed4166a96e753d2fe8f7f87fb0023ab50a1b0
-- Rebuild with addons/tools/update_disenchant_exclusions.py; see the guide for provenance.
for _, itemID in ipairs({
    1113, 1114, 1199, 1254, 1255, 1487, 2136, 2288, 3249, 3772, 3878, 4614, 5222, 5223,
    5226, 5227, 5228, 5229, 5230, 5231, 5232, 5349, 5350, 5406, 5407, 5408, 5409, 5509,
    5510, 5511, 5512, 5513, 5514, 5522, 6833, 6835, 8007, 8008, 8075, 8076, 8077, 8078,
    8079, 9421, 11287, 11288, 11289, 12185, 12584, 13602, 13603, 13699, 13700, 13701, 14894, 15200,
    16315, 16335, 16336, 16337, 16341, 16342, 16345, 16367, 16369, 16370, 16391, 16392, 16393, 16394,
    16395, 16396, 16397, 16398, 16399, 16400, 16401, 16402, 16403, 16404, 16405, 16406, 16407, 16409,
    16410, 16411, 16412, 16413, 16414, 16415, 16416, 16417, 16418, 16419, 16420, 16421, 16422, 16423,
    16424, 16425, 16426, 16427, 16428, 16429, 16430, 16431, 16432, 16433, 16434, 16435, 16436, 16437,
    16438, 16439, 16440, 16441, 16442, 16443, 16444, 16445, 16446, 16447, 16448, 16449, 16450, 16451,
    16452, 16453, 16454, 16455, 16456, 16457, 16458, 16459, 16460, 16461, 16462, 16463, 16464, 16465,
    16466, 16467, 16468, 16469, 16470, 16471, 16472, 16473, 16474, 16475, 16476, 16477, 16478, 16479,
    16480, 16481, 16482, 16483, 16484, 16485, 16486, 16487, 16488, 16489, 16490, 16491, 16492, 16493,
    16494, 16495, 16496, 16497, 16498, 16499, 16500, 16501, 16502, 16503, 16504, 16505, 16506, 16507,
    16508, 16509, 16510, 16511, 16512, 16513, 16514, 16515, 16516, 16517, 16518, 16519, 16520, 16521,
    16522, 16523, 16524, 16525, 16527, 16528, 16529, 16530, 16531, 16532, 16533, 16534, 16535, 16536,
    16537, 16538, 16539, 16540, 16541, 16542, 16543, 16544, 16545, 16546, 16547, 16548, 16549, 16550,
    16551, 16552, 16553, 16554, 16555, 16556, 16557, 16558, 16559, 16560, 16561, 16562, 16563, 16564,
    16565, 16566, 16567, 16568, 16569, 16570, 16571, 16572, 16573, 16574, 16575, 16576, 16577, 16578,
    16579, 16580, 16892, 16893, 16895, 16896, 17191, 17562, 17563, 17564, 17565, 17566, 17567, 17568,
    17569, 17570, 17571, 17572, 17573, 17574, 17575, 17576, 17577, 17578, 17579, 17580, 17581, 17582,
    17583, 17584, 17585, 17586, 17587, 17588, 17589, 17590, 17591, 17592, 17593, 17594, 17595, 17596,
    17597, 17598, 17599, 17600, 17601, 17602, 17603, 17604, 17605, 17606, 17607, 17608, 17609, 17610,
    17611, 17612, 17613, 17614, 17615, 17616, 17617, 17618, 17619, 17620, 17621, 17622, 17623, 17624,
    17625, 17690, 17691, 17900, 17901, 17902, 17903, 17904, 17905, 17906, 17907, 17908, 17909, 18427,
    18428, 18429, 18430, 18432, 18434, 18435, 18436, 18437, 18440, 18441, 18442, 18443, 18444, 18445,
    18447, 18448, 18449, 18452, 18453, 18454, 18455, 18456, 18457, 18461, 18488, 18489, 18492, 18582,
    18583, 18584, 18659, 18703, 18704, 18705, 18707, 18708, 18713, 18715, 18724, 18747, 18825, 18826,
    18827, 18828, 18830, 18831, 18833, 18834, 18835, 18836, 18837, 18838, 18840, 18843, 18844, 18845,
    18846, 18847, 18848, 18849, 18850, 18851, 18852, 18853, 18854, 18855, 18856, 18857, 18858, 18859,
    18860, 18862, 18863, 18864, 18865, 18866, 18867, 18868, 18869, 18871, 18873, 18874, 18876, 18877,
    19004, 19005, 19006, 19007, 19008, 19009, 19010, 19011, 19012, 19013, 19083, 19084, 19085, 19086,
    19087, 19088, 19089, 19090, 19091, 19092, 19093, 19094, 19095, 19096, 19097, 19098, 19099, 19100,
    19101, 19102, 19103, 19104, 19308, 19309, 19310, 19311, 19312, 19315, 19319, 19320, 19321, 19323,
    19324, 19325, 19510, 19511, 19512, 19513, 19514, 19515, 19516, 19517, 19518, 19519, 19520, 19521,
    19522, 19523, 19524, 19525, 19526, 19527, 19528, 19529, 19530, 19531, 19532, 19533, 19534, 19535,
    19536, 19537, 19538, 19539, 19540, 19541, 19542, 19543, 19544, 19545, 19546, 19547, 19548, 19549,
    19550, 19551, 19552, 19553, 19554, 19555, 19556, 19557, 19558, 19559, 19560, 19561, 19562, 19563,
    19564, 19565, 19566, 19567, 19568, 19569, 19570, 19571, 19572, 19573, 19574, 19575, 19576, 19577,
    19578, 19579, 19580, 19581, 19582, 19583, 19584, 19585, 19586, 19587, 19588, 19589, 19590, 19591,
    19592, 19593, 19594, 19595, 19596, 19597, 19598, 19599, 19600, 19601, 19602, 19603, 19604, 19605,
    19606, 19607, 19608, 19609, 19610, 19611, 19612, 19613, 19614, 19615, 19616, 19617, 19618, 19619,
    19620, 19621, 19696, 19707, 19708, 19709, 19710, 19711, 19712, 19713, 19714, 19715, 19782, 19783,
    19784, 19785, 19786, 19787, 19788, 19789, 19790, 19813, 19814, 19815, 19816, 19817, 19818, 19819,
    19820, 19821, 19822, 19823, 19824, 19825, 19826, 19827, 19828, 19829, 19830, 19831, 19832, 19833,
    19834, 19835, 19836, 19838, 19839, 19840, 19841, 19842, 19843, 19844, 19845, 19846, 19847, 19848,
    19849, 19972, 20033, 20034, 20041, 20042, 20043, 20044, 20045, 20046, 20047, 20048, 20049, 20050,
    20051, 20052, 20053, 20054, 20055, 20056, 20057, 20058, 20059, 20060, 20061, 20068, 20069, 20070,
    20071, 20072, 20073, 20088, 20089, 20090, 20091, 20092, 20093, 20094, 20095, 20096, 20097, 20098,
    20099, 20100, 20101, 20102, 20103, 20104, 20105, 20106, 20107, 20108, 20109, 20110, 20111, 20112,
    20113, 20114, 20115, 20116, 20117, 20118, 20119, 20120, 20121, 20122, 20123, 20124, 20125, 20126,
    20127, 20128, 20129, 20145, 20150, 20151, 20152, 20153, 20154, 20155, 20156, 20157, 20158, 20159,
    20160, 20161, 20162, 20163, 20164, 20165, 20166, 20167, 20168, 20169, 20170, 20171, 20172, 20173,
    20174, 20175, 20176, 20177, 20178, 20179, 20180, 20181, 20182, 20183, 20184, 20185, 20186, 20187,
    20188, 20189, 20190, 20191, 20192, 20193, 20194, 20195, 20196, 20197, 20198, 20199, 20200, 20201,
    20202, 20203, 20204, 20205, 20206, 20207, 20208, 20209, 20210, 20211, 20212, 20214, 20220, 20241,
    20283, 20402, 20403, 20406, 20407, 20408, 20425, 20426, 20427, 20428, 20429, 20430, 20431, 20434,
    20437, 20438, 20439, 20440, 20441, 20442, 20443, 20444, 20487, 20488, 20583, 20584, 20585, 20586,
    20587, 20588, 20589, 20590, 20591, 20592, 20593, 20594, 20595, 20596, 20597, 20598, 20644, 20866,
    20867, 20868, 20869, 20870, 20871, 20872, 20873, 20874, 20875, 20876, 20877, 20878, 20879, 20881,
    20882, 20949, 21103, 21104, 21105, 21106, 21107, 21108, 21109, 21110, 21115, 21116, 21117, 21118,
    21119, 21120, 21154, 21157, 21176, 21189, 21190, 21196, 21197, 21198, 21199, 21200, 21201, 21202,
    21203, 21204, 21205, 21206, 21207, 21208, 21209, 21210, 21218, 21220, 21221, 21236, 21321, 21323,
    21324, 21326, 21392, 21393, 21394, 21395, 21396, 21397, 21398, 21399, 21400, 21401, 21402, 21403,
    21404, 21405, 21406, 21407, 21408, 21409, 21410, 21411, 21412, 21413, 21414, 21415, 21416, 21417,
    21418, 21528, 21538, 21539, 21540, 21541, 21542, 21543, 21544, 21563, 21565, 21566, 21567, 21568,
    22276, 22277, 22278, 22279, 22280, 22281, 22282, 22373, 22374, 22375, 22376, 22651, 22672, 22673,
    22676, 22726, 22727, 22740, 22741, 22742, 22743, 22744, 22745, 22746, 22747, 22748, 22749, 22750,
    22752, 22753, 22843, 22852, 22855, 22856, 22857, 22858, 22859, 22860, 22862, 22863, 22864, 22865,
    22867, 22868, 22869, 22870, 22872, 22873, 22874, 22875, 22876, 22877, 22878, 22879, 22880, 22881,
    22882, 22883, 22884, 22885, 22886, 22887, 22895, 22897, 23206, 23207, 23243, 23244, 23251, 23252,
    23253, 23254, 23255, 23256, 23257, 23258, 23259, 23260, 23261, 23262, 23263, 23264, 23272, 23273,
    23274, 23275, 23276, 23277, 23278, 23279, 23280, 23281, 23282, 23283, 23284, 23285, 23286, 23287,
    23288, 23289, 23290, 23291, 23292, 23293, 23294, 23295, 23296, 23297, 23298, 23299, 23300, 23301,
    23302, 23303, 23304, 23305, 23306, 23307, 23308, 23309, 23310, 23311, 23312, 23313, 23314, 23315,
    23316, 23317, 23318, 23319, 23451, 23452, 23453, 23454, 23455, 23456, 23464, 23465, 23466, 23467,
    23468, 23469, 23558, 23570, 33154, 44803, 49715, 98550, 122270, 122284, 190307, 190308, 191477, 203745,
    203746, 203747, 203748, 203749, 203990, 203991, 203993, 203994, 204174, 204441, 204703, 204716, 204795, 204806,
    204809, 204912, 205022, 205215, 205228, 205230, 205420, 205683, 205685, 205897, 205905, 205932, 205940, 205944,
    205945, 205947, 205949, 205950, 205951, 205979, 206032, 206155, 206168, 206169, 206264, 206381, 206382, 206386,
    206387, 206388, 206954, 206963, 206970, 206989, 206992, 208414, 208687, 208689, 208701, 208741, 208744, 208750,
    208753, 208758, 208771, 208772, 208777, 208778, 208799, 208849, 208851, 208853, 209611, 209612, 209613, 209614,
    209615, 209616, 209617, 209618, 209619, 209620, 209621, 209622, 209623, 209624, 209625, 209626, 209852, 210015,
    210137, 210195, 210252, 210322, 210500, 210534, 210569, 210573, 210589, 210596, 210653, 210654, 210746, 210779,
    210811, 210817, 210818, 210820, 210822, 210823, 210824, 210825, 210979, 210980, 211205, 211247, 211385, 211386,
    211387, 211390, 211391, 211392, 211393, 211472, 211476, 211477, 211488, 211514, 211530, 211531, 211691, 212548,
    212549, 212551, 212552, 212559, 212560, 212561, 212562, 213074, 213086, 213090, 213093, 213094, 213096, 213098,
    213100, 213101, 213102, 213103, 213104, 213109, 213110, 213111, 213112, 213117, 213118, 213119, 213120, 213122,
    213123, 213124, 213125, 213126, 213128, 213129, 213130, 213131, 213132, 213136, 213137, 213138, 213139, 213140,
    213141, 213142, 213143, 213144, 213583, 216491, 216492, 216606, 216748, 217287, 217398, 217399, 217736, 219147,
    219345, 219927, 220164, 220165, 220216, 220217, 220360, 220610, 220612, 220613, 220614, 220616, 220617, 220618,
    220682, 220687, 220754, 220791, 220913, 220915, 221020, 221191, 221261, 221262, 221267, 221344, 221418, 221428,
    221433, 221445, 221461, 221473, 221480, 221481, 221482, 221483, 221487, 221488, 221489, 221490, 221499, 221510,
    221511, 221512, 221513, 221514, 221515, 221516, 221517, 221979, 221980, 221981, 223147, 223288, 223330, 223331,
    223332, 223333, 223334, 223335, 223336, 223337, 225686, 225687, 225688, 225689, 225690, 225691, 225740, 225838,
    225914, 225955, 226252, 226404, 226406, 226407, 226408, 226409, 226410, 226411, 226412, 226413, 226414, 226415,
    226416, 226417, 226418, 226419, 226420, 226587, 226678, 226679, 226680, 226694, 227337, 227338, 227339, 227340,
    227341, 227343, 227344, 227345, 227346, 227347, 227348, 227350, 227351, 227352, 227354, 227356, 227357, 227359,
    227360, 227361, 227365, 227366, 227368, 227369, 227370, 227371, 227372, 227373, 227375, 227376, 227377, 227379,
    227381, 227382, 227383, 227384, 227385, 227387, 227388, 227390, 227391, 227392, 227393, 227394, 227395, 227397,
    227398, 227399, 227401, 227403, 227404, 227444, 227456, 227746, 227749, 227921, 227922, 228123, 228124, 228126,
    228324, 228659, 228696, 228697, 228749, 229368, 231386, 231778, 231828, 231829, 231837, 231841, 231903, 232312,
    232358, 232414, 232458, 232459, 232460, 232461, 232462, 234819, 235044, 235597, 235598, 235599, 235600, 235601,
    235602, 235603, 235604, 235605, 236354, 236355, 236356, 236357, 236382, 236383, 236384, 236385, 236393, 236394,
    236395, 236396, 236878, 236879, 236880, 237011, 237024, 242269, 242270, 242271, 242362, 243065, 244228, 244229,
    244230, 244352, 246213, 247684, 247789, 247876, 249144, 249232, 249234, 249237, 249385, 253258, 260704, 264908,
    268873, 268880, 268881, 268882, 268883, 268912, 268913, 270084, 271720, 271722, 271723, 271724, 271725, 271726,
    271727, 271728, 271729, 271730, 271731, 271733, 271734, 271735, 271736, 271737, 271738, 271739, 271742, 271743,
    271744, 271746, 271747, 271748, 271749, 271750, 271751, 271752, 271753, 271754, 271755, 271756, 271757, 271758,
    271759, 271760, 271761, 271762, 271763, 271764, 271765, 271880, 271903, 271904, 271905, 271906, 271908, 271909,
    271910, 271911, 271913, 271914, 271915, 271916, 271917, 271918, 271919, 271920, 271940, 271941, 271945, 271946,
    271955, 272053, 272054, 272055, 272056, 272057, 272058, 272059, 272060, 272061, 272062, 272064, 272065, 272066,
    272067, 272068, 272069, 272070, 272071, 272072, 272073, 272074, 272075, 272095, 272096, 272097, 272098, 272105,
    272451, 272452, 272453, 272454, 272455, 272456, 272457, 272458, 272459, 272461, 272462, 272463, 272464, 272465,
    272467, 272468, 272469, 272470, 272471, 272472, 272473, 272474, 272475, 272476, 272477, 272478, 272479, 272480,
    272481, 272483, 272484, 272485, 272486, 272487, 272488, 272489, 272490, 272492, 272494, 272495, 272496, 272497,
    272498, 272499, 272500, 272501, 272502, 272503, 272504, 272505, 272506, 272507, 272508, 272509, 272510, 272511,
    272512, 272513, 272514, 272515, 272516, 272517, 272518, 272519, 272520, 272521, 272522, 272523, 272524, 272525,
    272526, 272527, 272528, 272529, 272530, 272531, 272532, 272533, 272534, 272535, 272536, 272537, 272538, 272539,
    272540, 272541, 272542, 272543, 272544, 272545, 272548, 272549, 272550, 272551, 272552, 272553, 272554, 272555,
    272556, 272557, 272558, 272559, 272560, 272561, 272562, 272563, 272564, 272565, 272566, 272567, 272568, 272569,
    272570, 272571, 272572, 272573, 272574, 272575, 272576, 272577, 272578, 272579, 272580, 272581, 272582, 272589,
    272591, 272592, 272593, 272594, 272595, 272596, 272597, 272598, 272599, 272600, 272601, 272602, 272603, 272604,
    272606, 272608, 272609, 272611, 272614, 272617, 272619, 272625, 272626, 272627, 272630, 272634, 272636, 272637,
    272640, 272641, 272642, 272643, 272647, 272648, 272649, 272650, 272656, 272657, 272663, 272669, 272670, 272671,
    272677, 272678, 272680, 272681, 272682, 272683, 272684, 272685, 272686, 272693, 272698, 272699, 272700, 272701,
    272702, 272703, 272704, 272705, 272706, 272707, 272708, 272709, 272710, 272711, 272712, 272713, 272715, 272716,
    272717, 272718, 272719, 272720, 272721, 272722, 272723, 272724, 272725, 272726, 272727, 272728, 272729, 272730,
    272731, 272732, 272733, 272734, 272735, 272736, 272737, 272738, 272739, 272740, 272741, 272742, 272743, 272744,
    272745, 272746, 272747, 272748, 272749, 272750, 272751, 272752, 272753, 272754, 272755, 272756, 272757, 272758,
    272759, 272760, 272761, 272762, 272763, 272764, 272765, 272766, 272767, 272768, 272769, 272770, 272771, 272772,
    272773, 272774, 272775, 272776, 272777, 272778, 272779, 272780, 272781, 272782, 272783, 272784, 272785, 272786,
    272787, 272788, 272789, 272790, 272791, 272792, 272793, 272794, 272795, 272796, 272797, 272800, 272801, 272802,
    272803, 272804, 272805, 272806, 272807, 272808, 272809, 272810, 272811, 272812, 272813, 272814, 272815, 272816,
    272817, 272818, 272819, 272820, 272821, 272822, 272823, 272824, 272825, 272828, 272830, 272834, 272835, 272838,
    272839, 272840, 272841, 272842, 272843, 272844, 272845, 272846, 272847, 272848, 272849, 272850, 272851, 272852,
    272853, 272854, 272855, 272856, 272857, 272858, 272859, 273324, 273325, 273327, 273328, 273329, 273330, 273331,
    273332, 273333, 273334, 273336, 273337, 273338, 273339, 273340, 273341, 273342, 273343, 273344, 273345, 273346,
    273347, 273348, 273349, 273350, 273351, 273352, 273353, 273355, 273356, 273357, 273358, 273359, 273360, 273361,
    273362, 273363, 273364, 273365, 273366, 273367, 273368, 273369, 273370, 273371, 273372, 273373, 273374, 273375,
    273377, 273378, 273379, 273380, 273381, 273382, 273383, 273384, 273385, 273386, 273387, 273388, 273389, 273390,
    273391, 273392, 273393, 273394, 273395, 273396, 273397, 273398, 273399, 273400, 273401, 273402, 273403, 273404,
    273405, 273406, 273407, 273408, 273409, 273410, 273411, 273412, 273413, 273414, 273415, 273416, 273417, 273418,
    273419, 273420, 273421, 273422, 273423, 273424, 273425, 273426, 273427, 273428, 273429, 273430, 273431, 273432,
    273433, 273434, 273435, 273436, 273443, 273444, 273445, 273447, 273448, 273449, 273450, 274021, 274022, 274023,
    274024, 274025, 274165, 274176, 274177, 274178, 274179, 274180, 274181, 274182, 274183, 274184, 274185, 274186,
    274187, 274188, 274189, 274190, 274192, 274193, 274194, 274195, 274196, 274197, 274198, 274199, 274200, 274201,
    274202, 274203, 274204, 274205, 274206, 274207, 274208, 274209, 274210, 274211, 274212, 274213, 274214, 274215,
    274217, 274218, 274219, 274220, 274221, 274222, 274223, 274224, 274225, 274226, 274227, 274228, 274229, 274230,
    274231, 274232, 274233, 274234, 274235, 274236, 274237, 274238, 274239, 274240, 274241, 274244, 274245, 274246,
    274247, 274248, 274249, 274250, 274251, 274252, 274253, 274254, 274255, 274256, 274257, 274258, 274259, 274417,
    274418, 274419, 274420, 274444, 274445, 274740, 274741, 274742, 274743, 274744, 274745, 274746, 274747, 274748,
    274749, 274750, 274751, 274752, 274753, 274754, 274755, 274756, 274757, 274758, 274759, 274760, 274761, 274917,
    274968, 274969, 275229, 275238, 275239, 275240, 275241, 275242, 275243, 275244, 275437, 275730, 275818, 275968,
    275969, 275970, 275971, 275972, 275973, 275974, 275975, 275976, 275977, 275979, 275980, 275981, 275982, 275983,
    275984, 276199, 276200, 276201, 276202, 276203, 276204, 276272, 276273, 276274, 276278, 276279, 276280, 276782,
    278030, 278157, 278158, 278468, 278469, 279173, 279174, 279175, 279176, 279177, 279178, 279179, 279180, 279181,
    279182, 280179, 280180, 280404, 280544, 280611, 280614, 280623, 280729, 280740, 281060, 281166, 281167, 281168,
    281347, 281348, 281349, 281350, 281352, 281356, 281358, 281359, 281371, 281685, 281686, 281687, 281688, 281689,
    281690, 281691, 281692, 281693, 281694, 281695, 281696, 281697, 281698, 281699, 281700, 281701, 281702, 281703,
    281704, 281705, 281706, 281707, 281708, 281709, 281710, 281711, 281712, 281713, 281714, 281715, 281716, 281717,
    281718, 281719, 281720, 281721, 281722, 281723, 281724, 281725, 281727, 281728, 281729, 281730, 281731, 281732,
    281733, 282006, 282011, 282013, 282018, 284092, 284093, 285327, 285352, 285353, 285354, 286263, 286264, 286265,
    286266, 286267, 286268, 286270, 286271, 286272, 286273, 286274, 286275, 286279, 286280, 286281, 286283, 286284,
    286287, 286288, 286290, 286291, 286292, 286293, 286294, 286298, 286299, 286300, 286302, 286304, 286306, 286307,
    286308, 286309, 286310, 286311, 286312, 286313, 286314, 286315, 286316, 286317, 286318, 286327, 286328, 286415,
    286724, 286727, 286756, 287090, 287620, 287621, 287622, 287623, 287624, 287625, 287626, 287627, 287628, 287647,
    287648, 287971, 287972, 287973, 287974, 287975, 287976, 287977, 287978, 287979, 287980, 288185, 289303, 291005,
}) do excludedItems[itemID] = true end
-- END GENERATED DISENCHANT EXCLUSIONS
function FP.IsDisenchantExcluded(itemID) return excludedItems[itemID] == true end

-- Base Forever yields, by ITEM level (not the character level required to equip).
-- Independently implemented from published game-data analysis; sources and assumptions
-- are documented in addons/README.md. This is an estimate, not a server loot query.
FP.disenchantYieldVersion = 1
local bands = {
    {max = 15, dust = 10940, dustMin = 1, dustMax = 2, essence = 10938, essenceMax = 2},
    {max = 20, dust = 10940, dustMin = 2, dustMax = 3, essence = 10939, essenceMax = 2, shard = 10978},
    {max = 25, dust = 10940, dustMin = 4, dustMax = 6, essence = 10998, weaponEssence = 10939, essenceMax = 2,
        shard = 10978, armorShardChance = 0.10},
    {max = 30, dust = 11083, dustMin = 1, dustMax = 2, essence = 11082, weaponEssence = 10939, essenceMax = 2, shard = 11084},
    {max = 35, dust = 11083, dustMin = 2, dustMax = 5, essence = 11134, essenceMax = 2, shard = 11138},
    {max = 40, dust = 11137, dustMin = 1, dustMax = 2, essence = 11135, essenceMax = 2, shard = 11139},
    {max = 45, dust = 11137, dustMin = 2, dustMax = 5, essence = 11174, essenceMax = 2, shard = 11177},
    {max = 50, dust = 11176, dustMin = 1, dustMax = 2, essence = 11175, essenceMax = 2, shard = 11178},
    {max = 55, dust = 11176, dustMin = 2, dustMax = 5, essence = 16202, essenceMax = 2, shard = 14343},
    {max = 60, dust = 16204, dustMin = 1, dustMax = 2, essence = 16203, essenceMax = 2, shard = 14344},
    {max = math.huge, dust = 16204, dustMin = 2, dustMax = 5, essence = 16203, essenceMax = 3, shard = 14344},
}

local function account()
    ForeverProfitAccountDB = ForeverProfitAccountDB or {markets = {}}
    ForeverProfitAccountDB.markets = ForeverProfitAccountDB.markets or {}
    local markets = ForeverProfitAccountDB.markets
    markets[FP.marketKey] = markets[FP.marketKey] or {characters = {}, outcomes = {}}
    markets[FP.marketKey].characters = markets[FP.marketKey].characters or {}
    markets[FP.marketKey].outcomes = markets[FP.marketKey].outcomes or {}
    return markets[FP.marketKey]
end

function FP.UpdateDisenchanter()
    local guid = FP.Call(UnitGUID, "player")
    if not guid then return end
    local known = FP.Call(C_SpellBook and C_SpellBook.ContainsAnyDisenchantSpell)
    if known == nil then known = FP.Call(IsPlayerSpell or IsSpellKnown, 13262) end
    if known ~= nil then account().characters[guid] = known and {name = FP.Call(UnitName, "player"), at = time()} or nil end
end

-- Deal-list redraws reuse short-lived checks. Direct estimates and purchase
-- checks always read the client again; no SavedVariables store eligibility.
local clientChecks, checkCount = {}, 0
function FP.ClearDisenchantEligibility(itemID)
    if itemID then clientChecks[itemID] = nil else clientChecks, checkCount = {}, 0 end
end

local function contains(text, value)
    return type(value) == "string" and value ~= "" and text:find(value, 1, true)
end

local function clientDisallows(key, link, cached)
    local byKey = not link and C_TooltipInfo and C_TooltipInfo.GetItemKey
    local getter = C_TooltipInfo and (link and C_TooltipInfo.GetHyperlink or byKey or C_TooltipInfo.GetItemByID)
    if not getter then return false end -- Legacy clients still use the built-in restrictions.
    local reference = link or FP.KeyString(key)
    local bucket = clientChecks[key.itemID]
    local previous = bucket and bucket[reference]
    if cached and previous and previous.getter == getter and previous.language == ITEM_DISENCHANT_NOT_DISENCHANTABLE and
        GetTime() >= previous.at and GetTime() - previous.at < 10 then return previous.blocked end
    local tooltip
    if byKey then tooltip = FP.Call(getter, key.itemID, key.itemLevel or 0, key.itemSuffix or 0)
    else tooltip = FP.Call(getter, link or key.itemID) end
    if type(tooltip) ~= "table" or (canaccessallvalues and not canaccessallvalues(tooltip)) or
        type(tooltip.lines) ~= "table" or #tooltip.lines == 0 then
        if bucket then bucket[reference] = nil end
        return nil
    end
    local blocked, readable, unreadable = false, false, false
    for _, line in ipairs(tooltip.lines) do
        if canaccessallvalues and not canaccessallvalues(line) then unreadable = true
        elseif type(line) == "table" then
            for _, field in ipairs({"leftText", "rightText"}) do
                local text = line[field]
                if canaccessallvalues and not canaccessallvalues(text) then unreadable = true
                elseif type(text) == "string" and text ~= "" then
                    readable = true
                    local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%s*(.-)%s*$")
                    if contains(text, ITEM_DISENCHANT_NOT_DISENCHANTABLE) or
                        (type(ITEM_CONJURED) == "string" and ITEM_CONJURED ~= "" and plain == ITEM_CONJURED) or
                        (type(ITEM_BIND_QUEST) == "string" and ITEM_BIND_QUEST ~= "" and plain == ITEM_BIND_QUEST) then blocked = true end
                end
            end
        end
    end
    if not readable or (unreadable and not blocked) then
        if bucket then bucket[reference] = nil end
        return nil
    end
    if checkCount >= 4096 then clientChecks, checkCount = {}, 0 end
    bucket = clientChecks[key.itemID] or {}; clientChecks[key.itemID] = bucket
    if not bucket[reference] then checkCount = checkCount + 1 end
    bucket[reference] = {blocked = blocked, getter = getter, language = ITEM_DISENCHANT_NOT_DISENCHANTABLE, at = GetTime()}
    return blocked
end

-- true: supported equipment with no known prohibition; false: ineligible;
-- nil: metadata/tooltip still loading. The collector uses metadata-only checks
-- once per group; deferred valuation reads the tooltip outside the full scan.
function FP.DisenchantEligibility(key, link, facts, mode)
    local loading, blocked = "Item data is loading.", "This item cannot be disenchanted."
    if not FP.KeyString(key) then return nil, loading end
    if FP.IsDisenchantExcluded(key.itemID) or (key.battlePetSpeciesID or 0) ~= 0 then return false, blocked end
    facts = facts or FP.ItemFacts(link or key.itemID)
    if (facts.classID and facts.classID ~= 2 and facts.classID ~= 4) or
        (facts.quality and facts.quality ~= 2 and facts.quality ~= 3 and facts.quality ~= 4) or
        facts.bindType == 4 or (facts.classID == 4 and facts.subclassID == 5) or
        facts.equipLoc == "INVTYPE_BODY" or facts.equipLoc == "INVTYPE_TABARD" or
        facts.equipLoc == "INVTYPE_BAG" or facts.equipLoc == "INVTYPE_NON_EQUIP_IGNORE" then return false, blocked, facts end
    if facts.quality == nil or facts.classID == nil then
        if mode ~= "metadata" then FP.Call(C_Item and C_Item.RequestLoadItemDataByID, key.itemID) end
        return nil, loading, facts
    end
    if mode ~= "metadata" then
        if FP.Call(C_Item and C_Item.IsCosmeticItem, link or key.itemID) == true then return false, blocked, facts end
        local prohibited = clientDisallows(key, link, mode == "cached")
        if prohibited == true then return false, blocked, facts end
        if prohibited == nil then return nil, loading, facts end
    end
    return true, nil, facts
end

function FP.DisenchantOutcomes(key, link, mode)
    local eligible, reason, facts = FP.DisenchantEligibility(key, link, nil, mode)
    if not eligible then return nil, reason, eligible end
    local sample = account().outcomes[FP.KeyString(key)]
    local model = {source = "Built-in", samples = sample and sample.count or 0, outcomes = {}}
    local level = FP.Positive(key.itemLevel) and key.itemLevel or facts.level
    local band
    if FP.Positive(level) and level >= 5 then
        for _, candidate in ipairs(bands) do if level <= candidate.max then band = candidate; break end end
    end
    local function add(id, chance, minimum, maximum)
        model.outcomes[#model.outcomes + 1] = {itemID = id, chance = chance,
            minimum = minimum, maximum = maximum, average = chance * (minimum + maximum) / 2}
    end
    if band and facts.quality == 2 then
        local weapon = facts.classID == 2
        local primaryChance = band.shard and 0.75 or 0.80
        local shardChance = band.shard and (not weapon and band.armorShardChance or 0.05) or 0
        local secondaryChance = 1 - primaryChance - shardChance
        add(band.dust, weapon and secondaryChance or primaryChance, band.dustMin, band.dustMax)
        add(weapon and band.weaponEssence or band.essence, weapon and primaryChance or secondaryChance, 1, band.essenceMax)
        if band.shard then add(band.shard, shardChance, 1, 1) end
    elseif band and facts.quality == 3 and level >= 21 then
        add(band.shard, level >= 56 and 0.995 or 1, 1, 1)
        if level >= 56 then add(20725, 0.005, 1, 1) end
    elseif band and facts.quality == 4 and level >= 40 then
        -- Published epic quantities are incomplete: price only one material, visibly
        -- as a conservative yield, instead of inventing an average stack size.
        model.floor = true
        add(level >= 56 and 20725 or band.shard, 1, 1, 1)
    elseif sample and FP.Positive(sample.count) then
        model.source = "Observed"
        for id, quantity in pairs(sample.materials or {}) do
            if FP.Positive(quantity) then model.outcomes[#model.outcomes + 1] = {itemID = id, average = quantity / sample.count} end
        end
    end
    if #model.outcomes == 0 then
        if band and facts.quality == 3 and level >= 16 and level <= 20 then
            return nil, "Forever drops vary for this blue gear. A reliable average yield is unavailable.", true
        end
        return nil, "No supported disenchant yield for this item level and quality."
    end
    return model
end

function FP.DisenchantEstimate(key, link, getPrice, options)
    local estimate, reason, eligible = FP.DisenchantOutcomes(key, link, options and options.mode)
    if not estimate then return nil, reason, eligible end
    local total, missing, manual = 0, {}, false
    for _, outcome in ipairs(estimate.outcomes) do
        local price = (getPrice or FP.GetPrice)(outcome.itemID, nil, "output")
        outcome.price = price
        if not (options and options.skipVendor) then outcome.vendor = FP.ItemFacts(outcome.itemID).sellPrice end
        if not price or price.stale or price.incomplete or not FP.Positive(price.unit) then missing[#missing + 1] = FP.ItemName(outcome.itemID)
        else
            total = total + outcome.average * price.unit
            manual = manual or price.source == "Manual"
        end
    end
    estimate.canDisenchant = next(account().characters) ~= nil
    estimate.complete, estimate.manual = #missing == 0, manual
    if estimate.complete then
        estimate.gross = total
        estimate.net = total * (1 - (options and options.cut or FP.db.settings.cut))
    end
    if #missing > 0 then
        reason = "Scan missing or old material prices: " .. table.concat(missing, ", ") .. "."
    elseif estimate.source == "Observed" then
        reason = "Observed average from " .. estimate.samples .. " disenchant(s); limited evidence."
    elseif estimate.floor then reason = "Conservative estimate: one shard/crystal; epic quantities may be higher."
    else reason = "Built-in average yield; no recorded disenchants needed." end
    if estimate.complete then
        reason = reason .. " After the AH cut; material deposit losses excluded."
        if manual then reason = reason .. " Uses manual material prices." end
    end
    return estimate, reason
end

-- Recipe comparisons use the crafted output's yield, never its purchase price.
-- Kept separate from selling/planning routes: disenchanting consumes the output
-- and its materials still need a buyer. Redraws reuse the bounded eligibility cache.
function FP.RecipeDisenchantComparison(result, settings, getPrice)
    local recipe = result.recipe
    if not recipe.outputID or not FP.Positive(recipe.outputCount) or recipe.costUnsupported or
        (recipe.unsupported and not recipe.vendorEligible) then return end
    local estimate, reason, eligible = FP.DisenchantEstimate(FP.ItemKey(recipe.outputID, recipe.outputLink),
        recipe.outputLink, getPrice or FP.DisenchantMarketPrice, {mode = "cached", cut = settings.cut or 0.05})
    if not estimate and eligible == false then return end
    local comparison = {estimate = estimate, reason = reason, overhead = settings.overhead or 0,
        batch = result.batch or 1, outputCount = recipe.outputCount}
    if not estimate then return comparison end
    comparison.net = estimate.net and estimate.net * recipe.outputCount
    comparison.cost = result.materialsComplete and result.cost + comparison.overhead or nil
    for _, line in ipairs(result.lines) do
        if line.price and (line.price.stale or line.price.incomplete) then comparison.costStale = true end
        if line.price and (line.price.source == "Manual" or line.price.manual) then comparison.costManual = true end
    end
    if comparison.net and comparison.cost and not comparison.costStale then
        comparison.profit = comparison.net - comparison.cost
        comparison.batchProfit = comparison.profit * comparison.batch
        comparison.usable = not result.thin
    end
    return comparison
end

function FP.RecipeDisenchantHeadline(result)
    local de = result.disenchant
    return de and (FP.ColorText("DE profit / craft (est.): ", "estimate") .. FP.ProfitText(de.profit)) or nil
end

function FP.RecipeDisenchantDetails(result, compact)
    local de = result.disenchant
    if not de then return end
    local estimate = de.estimate
    local lines = {FP.ColorText(estimate and estimate.floor and "Craft to disenchant / conservative estimate" or
        "Craft to disenchant / average estimate", "estimate"),
        "DE value / craft after AH cut: " .. FP.MoneyText(de.net, "estimate"),
        "Disenchant profit / craft (estimate): " .. FP.ProfitText(de.profit, de.cost)}
    if compact and estimate then lines[#lines + 1] = "Disenchant / item (estimate): " .. FP.MoneyText(estimate.net, "estimate") end
    if not compact then
        lines[#lines + 1] = "DE profit / batch of " .. de.batch .. ": " .. FP.ProfitText(de.batchProfit)
        if de.overhead > 0 then lines[#lines + 1] = "Includes other AH loss / craft: " .. FP.CostText(de.overhead) end
        local sale = FP.FirstSaleEstimate(result)
        if de.usable and sale.profit ~= nil and not sale.stale then
            local difference = de.profit - sale.profit
            lines[#lines + 1] = "DE versus " .. sale.basis .. " / craft: " .. FP.ProfitText(difference)
            lines[#lines + 1] = FP.ColorText(difference > 0 and "Disenchanting has the higher estimated return." or
                difference < 0 and "Selling the crafted item has the higher estimated return." or "Estimated returns are equal.", "estimate")
        end
    end
    if not result.materialsComplete then lines[#lines + 1] = FP.ColorText("Scan missing crafting material prices to compare profit.", "warning")
    elseif de.costStale then lines[#lines + 1] = FP.ColorText("Craft prices are old; scan this recipe to compare profit.", "warning")
    elseif result.thin then lines[#lines + 1] = FP.ColorText("Not enough scanned crafting materials for this quantity.", "warning") end
    if not estimate or not estimate.complete then lines[#lines + 1] = FP.ColorText(de.reason, "warning") end
    if de.costManual then lines[#lines + 1] = FP.ColorText("Craft cost includes manual prices.", "muted") end
    if not compact and estimate then
        lines[#lines + 1] = FP.DisenchantDetails(estimate, de.reason)
        local facts = FP.ItemFacts(result.recipe.outputLink or result.recipe.outputID)
        if facts.bindType == 1 then lines[#lines + 1] = FP.ColorText("Bound output: this character must be able to disenchant it.", "warning") end
        lines[#lines + 1] = FP.ColorText("Sell the resulting materials at these prices. Random yields vary; lost material deposits are excluded.", "muted")
    end
    return table.concat(lines, "\n")
end

function FP.DisenchantYieldText(outcome)
    if not FP.Finite(outcome.chance) then return "Chance unknown" end
    local quantity = outcome.minimum == outcome.maximum and tostring(outcome.minimum) or
        (tostring(outcome.minimum) .. "-" .. tostring(outcome.maximum))
    return string.format("%g%% / %sx", outcome.chance * 100, quantity)
end

function FP.DisenchantMaterialPrices(outcome)
    local price = outcome.price
    return "AH " .. (price and FP.MoneyText(price.unit) .. (price.stale and " (old)" or "") or "Not scanned") ..
        " / Vendor " .. FP.MoneyText(outcome.vendor, "vendor")
end

-- Forever 1.60.1.71037, SkillLineAbility 7316 / spell 13262:
-- yellow 20, green (20 + 60) / 2 = 40, grey 60. These are difficulty
-- bands, not measured probabilities, and do not vary with the target's level.
-- Read the current character directly: an alt or a linked profession must
-- never supply the player's Enchanting rank.
function FP.DisenchantSkillUp()
    local skill, maximum, missing, found
    if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
        local professions = {pcall(GetProfessions)}
        if professions[1] then
            for index = 2, 8 do
                if professions[index] then
                    local name, _, rank, cap, _, _, skillID = FP.Call(GetProfessionInfo, professions[index])
                    if not name or not skillID then missing = true end
                    if skillID == 333 then skill, maximum, found = rank, cap, true; break end
                end
            end
        else missing = true end
    else missing = true end
    if not FP.Positive(skill) then
        return {text = (found or missing or not FP.professionsReady) and "Skill data loading" or "Requires Enchanting",
            role = "warning", known = false}
    end
    local result = {skill = skill, maximum = maximum, known = true, estimated = true}
    local difficulty = skill < 20 and 0 or skill < 40 and 1 or skill < 60 and 2 or 3
    if not FP.ForeignProfessionOpen() and not FP.ProfessionDataChanging() then
        local info = FP.Call(C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo, 13262)
        if info and info.recipeID == 13262 and info.learned == true then
            if info.canSkillUp == false then difficulty = 3; result.estimated = false
            elseif info.canSkillUp == true and ({[0]=true,[1]=true,[2]=true,[3]=true})[info.relativeDifficulty] then
                difficulty, result.estimated = info.relativeDifficulty, false
            end
        end
    end
    if difficulty < 3 and FP.Positive(maximum) and skill >= maximum then
        result.text, result.role = "At skill cap - train first", "warning"; return result
    end
    result.difficulty = difficulty
    result.text = ({[0]="Likely",[1]="Possible",[2]="Unlikely",[3]="No skill-up"})[difficulty]
    result.role = ({[0]="positive",[1]="warning",[2]="warning",[3]="muted"})[difficulty]
    return result
end

function FP.DisenchantSkillUpText(skill)
    skill = skill or FP.DisenchantSkillUp()
    local rank = skill.skill and (" (" .. skill.skill .. (FP.Positive(skill.maximum) and ("/" .. skill.maximum) or "") .. ")") or ""
    return FP.ColorText(skill.text, skill.role) .. FP.ColorText(rank, "muted")
end

-- A projection at today's unit prices, not a guarantee of supply or a random
-- simulation. Preserve fractions until display so 100 rolls aren't misrounded.
function FP.DisenchantProjection(estimate, cost, count)
    count = count or 100
    if not estimate or not estimate.complete or not FP.Finite(estimate.net) or
        not FP.Finite(cost) or cost < 0 or not FP.Positive(count) then return end
    return {count = count, cost = cost, average = estimate.net - cost,
        profit = (estimate.net - cost) * count, returns = estimate.net * count}
end

function FP.DisenchantTooltipLines(estimate, reason, options)
    local lines, o = {}, options or {}
    if o.compact and not o.expanded and (estimate or o.eligible == true) then
        local skill = FP.DisenchantSkillUp()
        if skill.known and skill.difficulty ~= 3 then
            FP.TooltipRow(lines, "Enchanting skill-up", FP.DisenchantSkillUpText(skill))
        end
        if estimate and estimate.net and (not o.bound or skill.known) then
            FP.TooltipRow(lines, estimate.floor and "Disenchant value (floor)" or "Disenchant value after AH cut",
                "~" .. FP.MoneyText(estimate.net, "estimate"))
            if o.hasCost and o.cost then
                local gain = estimate.net - o.cost
                FP.TooltipRow(lines, estimate.floor and "Conservative DE profit / item" or "Avg DE profit / item", FP.ProfitText(gain, o.cost))
            end
        elseif o.hasCost and estimate and not estimate.complete then
            FP.TooltipNote(lines, "Scan missing or old material prices.", "warning")
        end
        return lines
    end
    if not estimate then
        if o.eligible == true then
            FP.TooltipSection(lines, "Disenchanting", "estimate")
            FP.TooltipRow(lines, "Enchanting skill-up", FP.DisenchantSkillUpText())
        end
        FP.TooltipNote(lines, reason, "warning"); return lines
    end
    FP.TooltipSection(lines, estimate.floor and "Disenchant / conservative estimate" or "Disenchant / estimated yields", "estimate")
    FP.TooltipRow(lines, "Enchanting skill-up", FP.DisenchantSkillUpText())
    FP.TooltipRow(lines, "Disenchant value after AH cut", estimate.net and
        ((o.compact and "~" or "") .. FP.MoneyText(estimate.net, "estimate")) or "--", "warning")
    if o.hasCost then
        local projection = FP.DisenchantProjection(estimate, o.cost, 100)
        FP.TooltipRow(lines, "DE cost / item", o.cost ~= nil and
            (FP.CostText(o.cost) .. FP.ColorText(" (" .. (o.basis or "Scanned AH") .. ")", "muted")) or "Unknown", "warning")
        FP.TooltipRow(lines, estimate.floor and "Conservative DE profit / item" or "Avg DE profit / item",
            FP.ProfitText(projection and projection.average, o.cost), nil, "body")
        FP.TooltipRow(lines, estimate.floor and "Conservative profit / 100 DE" or "Expected profit / 100 DE",
            FP.ProfitText(projection and projection.profit), nil, "body")
    end
    for index, outcome in ipairs(estimate.outcomes) do
        FP.TooltipRow(lines, FP.ItemLabel(outcome.itemID), FP.ColorText(FP.DisenchantYieldText(outcome), "estimate"), nil, "body")
        if index == 1 then lines[#lines].gap = true end
        FP.TooltipRow(lines, "   " .. FP.DisenchantMaterialPrices(outcome),
            o.expanded and FP.ColorText(string.format("%g / 100 DE", outcome.average * 100), "muted") or nil, "muted")
    end
    if not estimate.complete then FP.TooltipNote(lines, "Scan missing or old material prices to calculate profit.", "warning") end
    if estimate.source == "Observed" then
        FP.TooltipNote(lines, "Observed averages; " .. estimate.samples .. " samples. Drop chances are unknown.")
    elseif estimate.floor then FP.TooltipNote(lines, "Conservative quantity estimate; actual yields may be higher.") end
    FP.TooltipNote(lines, o.hasCost and "100 at current unit prices; results vary. Lost deposits excluded." or
        "Average yields; character bonuses excluded. Individual results vary.")
    if o.expanded then
        if not estimate.complete then FP.TooltipNote(lines, reason, "warning")
        elseif estimate.source == "Built-in" then FP.TooltipNote(lines, "Built-in average yield; character bonuses excluded.") end
        FP.TooltipNote(lines, "Skill-ups follow your Enchanting rank, not item level.")
    end
    if o.bound then FP.TooltipNote(lines, "Bound items require an enchanter on this character.", "warning") end
    return lines
end

function FP.DisenchantDetails(estimate, reason)
    local lines = {FP.ColorText("Disenchant / item (estimate): ", "estimate") .. FP.MoneyText(estimate and estimate.net, "estimate"),
        FP.ColorText(reason or "", "muted")}
    if estimate then
        lines[#lines + 1] = "Enchanting skill-up: " .. FP.DisenchantSkillUpText()
        lines[#lines + 1] = FP.ColorText(estimate.source == "Built-in" and
            "Base yields; character bonuses excluded. Individual results vary." or "Recorded yields; individual results vary.", "muted")
        lines[#lines + 1] = FP.ColorText(estimate.canDisenchant and "Known enchanter on this realm/faction." or
            "Value shown for reference; an enchanter is needed.", "muted")
        for _, outcome in ipairs(estimate.outcomes) do
            lines[#lines + 1] = FP.ItemLabel(outcome.itemID, string.format("%.3fx %s / %s", outcome.average,
                FP.ItemName(outcome.itemID), FP.ColorText(FP.DisenchantYieldText(outcome), "estimate")))
            lines[#lines + 1] = FP.DisenchantMaterialPrices(outcome)
        end
    end
    return table.concat(lines, "\n")
end

local function snapshotBags()
    local items = {}
    if not C_Container or not ItemLocation then return items end
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
        for slot = 1, FP.Call(C_Container.GetContainerNumSlots, bag) or 0 do
            local info = FP.Call(C_Container.GetContainerItemInfo, bag, slot)
            if info and info.itemID then
                local location = FP.Call(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
                local link = FP.Call(C_Item and C_Item.GetItemLink, location)
                local key = FP.ItemKey(info.itemID, link)
                local identity = FP.KeyString(key)
                if identity then
                    local row = items[identity] or {key = key, count = 0}
                    row.count = row.count + (info.stackCount or 1); items[identity] = row
                end
            end
        end
    end
    return items
end

function FP.DisenchantEvent(event, unit, cast, spellID)
    if event == "UNIT_SPELLCAST_START" and unit == "player" and spellID == 13262 then
        FP.disenchantCast = {before = snapshotBags(), at = GetTime(), cast = cast}
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and unit == "player" and spellID == 13262 then
        local pending = FP.disenchantCast
        if pending and pending.cast == cast then pending.success = true end
    elseif (event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED") and unit == "player" then
        if FP.disenchantCast and FP.disenchantCast.cast == cast then FP.disenchantCast = nil end
    elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
        local pending = FP.disenchantCast
        if not pending or GetTime() - pending.at > 15 then FP.disenchantCast = nil; return end
        local outputs = {}
        for slot = 1, FP.Call(GetNumLootItems) or 0 do
            local link = FP.Call(GetLootSlotLink, slot)
            local id = link and tonumber(link:match("item:(%d+)"))
            local _, _, quantity = FP.Call(GetLootSlotInfo, slot)
            if not id or not FP.Positive(quantity) then return end
            outputs[id] = (outputs[id] or 0) + quantity
        end
        if next(outputs) then pending.outputs = outputs end
    elseif event == "LOOT_CLOSED" then
        local pending = FP.disenchantCast
        if pending then pending.closed = true; FP.DisenchantEvent("BAG_UPDATE_DELAYED") end
    elseif event == "BAG_UPDATE_DELAYED" then
        local pending = FP.disenchantCast
        if not pending then return end
        if GetTime() - pending.at > 15 then FP.disenchantCast = nil; return end
        if not pending.success or not pending.outputs or not pending.closed then return end
        local after, removed = snapshotBags(), {}
        for identity, item in pairs(pending.before) do
            local delta = item.count - (after[identity] and after[identity].count or 0)
            if delta > 0 then removed[#removed + 1] = {key = item.key, delta = delta} end
        end
        FP.disenchantCast = nil
        -- Attribute loot only when one item disappeared and every output was received.
        if #removed ~= 1 or removed[1].delta ~= 1 then return end
        for itemID, quantity in pairs(pending.outputs) do
            local identity = FP.KeyString(FP.ItemKey(itemID))
            local increase = (after[identity] and after[identity].count or 0) - (pending.before[identity] and pending.before[identity].count or 0)
            if increase ~= quantity then return end
        end
        local identity = FP.KeyString(removed[1].key)
        local samples = account().outcomes
        local sample = samples[identity] or {count = 0, materials = {}}
        sample.count = sample.count + 1
        for id, quantity in pairs(pending.outputs) do sample.materials[id] = (sample.materials[id] or 0) + quantity end
        samples[identity] = sample
    end
end

function FP.DisenchantMaterials(key, link, mode)
    local model = FP.DisenchantOutcomes(key, link, mode)
    local ids = {}; for _, outcome in ipairs(model and model.outcomes or {}) do ids[#ids + 1] = outcome.itemID end
    return ids
end

-- A focused scan prices these yield dependencies before valuing equipment.
function FP.DisenchantScanMaterials()
    local materials = {[20725] = true}
    for _, band in ipairs(bands) do
        materials[band.dust], materials[band.essence] = true, true
        if band.shard then materials[band.shard] = true end
        if band.weaponEssence then materials[band.weaponEssence] = true end
    end
    for _, sample in pairs(account().outcomes) do
        for id in pairs(sample.materials or {}) do if FP.Positive(id) then materials[id] = true end end
    end
    return materials
end
