// Test words, in the words.json format (LLD 15.2). Kept here (not read from
// chikuu/content) so the LLD 7.5 vectors stay fixed while content changes.
import 'dart:convert';

import 'package:chikuu_core/chikuu_core.dart';

Word _w(String json) => Word.fromJson((jsonDecode(json) as Map).cast<String, Object?>());

final elephant = _w('''{"id":"elephant","categories":["animals"],
 "te":{"script":"ఏనుగు","roman":"enugu","aliases":["enugu","enugulu","yenugu","ఏనుగు","ఎలిఫెంట్"]},
 "hi":{"script":"हाथी","roman":"haathi","aliases":["hathi","haathi","हाथी"]},
 "en":{"roman":"elephant","aliases":["elephant"]}}''');

final fish = _w('''{"id":"fish","categories":["animals"],
 "te":{"script":"చేప","roman":"chepa","aliases":["chepa","చేప"]},
 "hi":{"script":"मछली","roman":"machhli","aliases":["मछली"]},
 "en":{"roman":"fish","aliases":["fish"]}}''');

final monkey = _w('''{"id":"monkey","categories":["animals"],
 "te":{"script":"కోతి","roman":"koti","aliases":["koti","kothi","కోతి"]},
 "hi":{"script":"बंदर","roman":"bandar","aliases":["बंदर"]},
 "en":{"roman":"monkey","aliases":["monkey"]}}''');

final cow = _w('''{"id":"cow","categories":["animals"],
 "te":{"script":"ఆవు","roman":"aavu","aliases":["aavu","avu","ఆవు"]},
 "hi":{"script":"गाय","roman":"gaay","aliases":["gai","gaay","गाय"]},
 "en":{"roman":"cow","aliases":["cow"]}}''');

final cat = _w('''{"id":"cat","categories":["animals"],
 "te":{"script":"పిల్లి","roman":"pilli","aliases":["pilli","పిల్లి"]},
 "hi":{"script":"बिल्ली","roman":"billi","aliases":["billi","बिल्ली"]},
 "en":{"roman":"cat","aliases":["cat","cats"]}}''');

final dog = _w('''{"id":"dog","categories":["animals"],
 "te":{"script":"కుక్క","roman":"kukka","aliases":["kukka","కుక్క"]},
 "hi":{"script":"कुत्ता","roman":"kutta","aliases":["kutta","कुत्ता"]},
 "en":{"roman":"dog","aliases":["dog"]}}''');

final mango = _w('''{"id":"mango","categories":["fruits"],
 "te":{"script":"మామిడి పండు","roman":"mamidi pandu","aliases":["mamidi","maamidi","mamidi pandu","మామిడి","మామిడి పండు"]},
 "hi":{"script":"आम","roman":"aam","aliases":["aam","आम"]},
 "en":{"roman":"mango","aliases":["mango"]}}''');

final banana = _w('''{"id":"banana","categories":["fruits"],
 "te":{"script":"అరటి పండు","roman":"arati pandu","aliases":["arati","arati pandu","అరటి"]},
 "hi":{"script":"केला","roman":"kela","aliases":["kela","केला"]},
 "en":{"roman":"banana","aliases":["banana"]}}''');

final apple = _w('''{"id":"apple","categories":["fruits"],
 "te":{"script":"ఆపిల్","roman":"aapil","aliases":["aapil","apil","ఆపిల్"]},
 "hi":{"script":"सेब","roman":"seb","aliases":["seb","सेब"]},
 "en":{"roman":"apple","aliases":["apple"]}}''');

final fiveFruits = [mango, banana, apple, elephant, cat];
