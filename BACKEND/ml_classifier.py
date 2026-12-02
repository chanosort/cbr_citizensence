"""
Hybrid Machine Learning + NLP Classifier for Cabadbaran CitizenSense.

Research basis:
- Madyatmadja et al. (2023): Linear SVM achieved the highest accuracy (89.2%) on
  citizen complaints compared to kNN, Random Forest, and AdaBoost. Accuracy depends
  on per-category training volume; continuous supervised retraining and lightweight
  data mining are favored over LLMs.
- Karsana et al. (2023): Compares SVM, Naive Bayes, and ANN using macro F1,
  noting that multi-label scores are lower than single-label scores.

Architecture (Render free-tier friendly):
- Trained locally via train_classifier.py and saved with joblib (model_artifact.joblib).
- Loaded once at FastAPI startup; NEVER trained on the server.
- Features: TF-IDF word n-grams (1, 2) + char_wb n-grams (2, 5), sublinear_tf=True,
  min_df=2, capped max_features (60,000 total).
- Primary category model: LinearSVC(class_weight="balanced") inside CalibratedClassifierCV.
- Multi-label office router: OneVsRestClassifier(CalibratedClassifierCV(LinearSVC(...))).
- First-stage keyword rules + thresholds loaded from classifier_config.json.
"""

from __future__ import annotations

import csv
import json
import os
import re
from collections import Counter, defaultdict
from typing import Dict, List, Optional, Tuple

import joblib

_BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DEFAULT_MODEL_PATH = os.path.join(_BASE_DIR, 'model_artifact.joblib')
DEFAULT_CONFIG_PATH = os.path.join(_BASE_DIR, 'classifier_config.json')

OFFICE_NAMES: Dict[int, str] = {
    1: 'City Engineering Office',
    2: 'City Health Office',
    3: 'City Environment & Natural Resources Office (CENRO)',
    4: 'City Social Welfare & Development Office (CSWDO)',
    5: 'City Disaster Risk Reduction & Management Office (CDRRMO)',
    6: 'City Public Safety Office (PSO)',
    7: "City Mayor's Office",
}

ALL_OFFICE_IDS: List[int] = sorted(OFFICE_NAMES.keys())

# High precision, multilingual cues for joint handling. These only add offices
# when the description explicitly mentions a second kind of issue.
_JOINT_OFFICE_CUES = {
    1: ('pothole', 'lubak', 'lungag', 'libaong', 'kalsada', 'karsada', 'dalan', 'tulay', 'taytayan', 'manhole', 'sirang tubo', 'broken pipe', 'water leak', 'barado ang kanal', 'baradong kanal', 'barado nga kanal', 'clogged drainage', 'drainage maintenance'),
    2: ('dengue', 'lamok', 'mosquito', 'mosquitoes', 'paak', 'magpaak', 'napaakan', 'kagat ng aso', 'napaakan ug iro', 'hospital', 'ospital', 'health center', 'food poisoning'),
    3: ('basura', 'garbage', 'trash', 'waste', 'illegal dumping', 'polusyon', 'pollution', 'tree hazard', 'fallen tree'),
    4: ('ayuda', 'financial assistance', 'tulong pinansyal', 'senior citizen', 'solo parent', 'child abuse', 'homeless'),
    5: ('baha', 'bumaha', 'binaha', 'nagbaha', 'flood', 'flooding', 'flash flood', 'overflowing', 'water rising', 'evacuation', 'rescue', 'landslide', 'pagguho ng lupa'),
    6: ('motor', 'motorsiklo', 'motorcycle', 'aksidente', 'accident', 'disgrasya', 'bangga', 'collision', 'trapiko', 'traffic', 'illegal parking', 'road obstruction'),
}

PROHIBITED_CLASS = 'Invalid_or_Spam'
PROHIBITED_CLASS_NAMES = {PROHIBITED_CLASS, 'Prohibited / Invalid'}

# Category Name -> (category_id, default_office_id, multilingual_keywords)
NLP_CATEGORIES: Dict[str, Tuple[int, int, List[str]]] = {
    'Road & Infrastructure': (1, 1, [
        'dalan', 'kalsada', 'karsada', 'guba nga dalan', 'lubak', 'libaong', 'lungag', 'liki',
        'tulay', 'taytayan', 'nahugno', 'natumpag', 'semento', 'aspalto', 'ali sa dalan',
        'giuba nga building', 'building', 'konstruksyon', 'buslot nga tubo', 'guba nga tubo',
        'walay tubig', 'walay agas', 'hinay ang agas', 'putol ang tubig', 'lapok sa dalan',
        'abli nga manhole', 'waiting shed', 'sidewalk', 'daan', 'butas sa daan', 'sira ang kalsada',
        'sirang tubo', 'walang tubig', 'tagas ng tubig', 'walang tulo', 'mahina ang tubig',
        'road', 'pothole', 'damaged road', 'broken street', 'cracked pavement', 'bridge',
        'asphalt', 'concrete', 'collapsed', 'repair road', 'manhole cover', 'water leak',
        'broken pipe', 'water supply', 'water quality', 'plumbing', 'leaking pipe', 'no water',
    ]),
    'Streetlights & Electricity': (2, 1, [
        'suga sa dalan', 'walay suga', 'ngitngit', 'ngitngit kaayo', 'kuryente', 'brownout', 'blackout',
        'poste sa kuryente', 'natumba nga poste', 'putol nga wire', 'nagbitay nga kable',
        'pundido nga suga', 'pundido', 'walay kuryente', 'nag-spark', 'kable sa kuryente',
        'ilaw sa kalsada', 'walang ilaw', 'madilim', 'poste ng kuryente', 'natumbang poste',
        'nakabiting wire', 'pundi ang ilaw', 'walang kuryente', 'streetlight', 'street light',
        'dark street', 'no street light', 'power outage', 'electric post', 'fallen pole',
        'exposed wire', 'dangling wire', 'transformer', 'electrical hazard', 'short circuit',
        'sparking wire', 'broken light', 'flickering light', 'no electricity', 'live wire',
    ]),
    'Drainage & Flooding': (3, 5, [
        'baha', 'lunop', 'niawas ang kanal', 'barado nga kanal', 'barado ang kanal',
        'tubig baha', 'sapa', 'suba', 'landslide', 'dahili sa yuta', 'evacuation',
        'miawas ang sapa', 'kanal', 'nagbaha', 'baha kaayo', 'puno ang kanal',
        'walay agasanan', 'drainage', 'nibaha', 'umaapaw ang kanal', 'baradong drainage',
        'baradong kanal', 'bumaha', 'pagguho ng lupa', 'binaha', 'mataas ang tubig',
        'flood', 'flooding', 'flash flood', 'clogged drainage', 'blocked canal',
        'overflowing drain', 'storm drain', 'stagnant water', 'waterlogging',
        'creek overflow', 'canal', 'soil erosion', 'mudslide', 'flooded street',
    ]),
    'Garbage & Sanitation': (4, 3, [
        'basura', 'hugaw', 'baho', 'bahoa', 'baho kaayo', 'wala gihakot nga basura', 'tambak nga basura',
        'dumpsite', 'paglabay ug basura', 'piggery nga baho', 'laina sa hangin', 'abog',
        'polusyon', 'aso', 'nagdaob', 'daob', 'walay truck sa basura', 'matumba nga kahoy',
        'marumi', 'mabaho', 'sobrang baho', 'hindi kinokolekta ang basura', 'tambak na basura',
        'nagsusunog ng basura', 'usok', 'garbage', 'trash', 'waste', 'uncollected garbage',
        'missed garbage', 'garbage pile', 'foul odor', 'stinking', 'illegal dumping',
        'litter', 'air pollution', 'foul air', 'dust pollution', 'smoke', 'open burning',
        'hazardous waste', 'overgrown branches', 'tree hazard', 'park maintenance', 'fallen tree',
    ]),
    'Health Concerns': (5, 2, [
        'sakit', 'hilanat', 'dengue', 'health center', 'tambalanan', 'tambal', 'doktor',
        'bakuna', 'iro nga laag', 'napaakan ug iro', 'kagat sa iro', 'rabies',
        'kalibanga', 'pan-os nga pagkaon', 'hilo sa pagkaon', 'ilaga', 'lamok', 'mga lamok',
        'paak', 'magpaak', 'kagat sa lamok', 'daghang lamok', 'patay nga hayop', 'lagnat', 'ospital', 'gamot', 'asong gala',
        'nakagat ng aso', 'kagat ng aso', 'pagtatae', 'food poisoning', 'sirang pagkain',
        'maraming lamok', 'kagat ng lamok', 'kinakagat ng lamok', 'health', 'hospital', 'clinic', 'medicine', 'disease', 'illness',
        'mosquito', 'mosquitoes', 'mosquito bite', 'mosquito bites',
        'dog bite', 'stray dog', 'stray dogs', 'food safety', 'contamination', 'unsanitary',
        'pest', 'rodent', 'mosquito', 'public health', 'dead animal', 'diarrhea', 'outbreak',
        'appointment', 'checkup', 'consultation', 'patient', 'nurse', 'doctor', 'rushed',
        'waiting hours', 'long wait', 'emergency room',
    ]),
    'Peace, Order & Public Safety': (6, 6, [
        'kawat', 'kawatan', 'tulis', 'holdap', 'away', 'kagubot', 'sinumbagay', 'dunggab',
        'pusil', 'buto sa pusil', 'droga', 'shabu', 'hubog nga nanggubot', 'hulga',
        'nag-away', 'snatcher', 'vandalism', 'nagsugal', 'curfew', 'magnanakaw', 'nakawan',
        'kaguluhan', 'suntukan', 'saksakan', 'baril', 'lasing na nagwawala', 'tanod',
        'sunog', 'sunog sa balay', 'sunog sa merkado', 'fire', 'fire incident', 'fire emergency',
        'theft', 'robbery', 'burglar', 'fight', 'violence', 'stabbing', 'gunshot',
        'shooting', 'illegal drugs', 'public intoxication', 'threat', 'peace and order',
        'graffiti', 'public drinking', 'lost and found', 'harassment', 'brawl', 'crime',
    ]),
    'Traffic & Transport': (7, 6, [
        'trapiko', 'trapik', 'huot ang kalsada', 'aksidente sa motor', 'nabanggaan', 'disgrasya',
        'illegal parking', 'nagbabag sa dalan', 'counterflow', 'gi-park', 'nagbabag sa gate',
        'bangga', 'walay traffic light', 'nakaharang sa daan', 'nakaparada sa daan',
        'traffic', 'traffic congestion', 'vehicle accident', 'motorcycle crash', 'collision',
        'blocked driveway', 'abandoned vehicle', 'road obstruction', 'reckless driving',
        'traffic sign', 'signal problem', 'public transport', 'tricycle', 'speeding',
    ]),
    'Social Welfare & Assistance': (8, 4, [
        'ayuda', 'tabang pinansyal', 'kabus', 'senior citizen', 'tiguwang', 'pwd',
        'solo parent', 'bata nga giabuso', 'giabandonar nga bata', '4ps', 'tabang sa lubong',
        'street dwellers', 'walay balay', 'medikal nga tabang', 'burial assistance', 'pensyon',
        'tulong pinansyal', 'mahirap', 'matanda', 'may kapansanan', 'tulong sa libing',
        'namamalimos', 'walang tirahan', 'tulong medikal', 'daycare', 'financial assistance',
        'disability', 'child abuse', 'indigent assistance', 'social welfare', 'mendicant',
        'day care', 'medical assistance', 'homeless', 'relief goods',
    ]),
    'Noise & Public Nuisance': (9, 6, [
        'saba', 'saba kaayo', 'pwerteng sabaha', 'videoke nga saba', 'karaoke sa gabii',
        'saba sa silingan', 'usig sa iro', 'disco sa karsada', 'tambutso', 'saba ang motor',
        'open pipe', 'saba sa tungang gabii', 'nag-videoke', 'ingay', 'sobrang ingay',
        'maingay', 'videoke sa hatinggabi', 'ingay ng kapitbahay', 'tahol ng aso', 'videoke',
        'noise', 'noise complaint', 'loud music', 'karaoke', 'barking dog', 'loud speaker',
        'public nuisance', 'loud muffler', 'machinery noise', 'noisy neighbor', 'loud exhaust',
    ]),
    'Other Concerns': (10, 7, [
        'mayor', 'reklamo sa barangay', 'opisyal', 'kapitan', 'pangutana', 'sugyot',
        'tindero sa dalan', 'illegal nga tindahan', 'serbisyo sa city hall', 'permiso',
        'tanggapan ng mayor', 'suhestiyon', 'illegal vendor', 'business permit',
        'mayor office', 'barangay official', 'general inquiry', 'city hall feedback',
        'other concern', 'illegal vending', 'consumer complaint', 'business complaint',
        'customer service', 'shipping', 'package', 'delivery', 'slow service', 'rude staff',
        'clearance', 'certificate', 'office delay', 'front desk', 'automated replies',
    ]),
}

_CAT_ID_TO_NAME: Dict[int, str] = {cid: name for name, (cid, _, _) in NLP_CATEGORIES.items()}

_CSV_TYPE_TO_CAT: Dict[str, str] = {
    'Water Supply Problem': 'Road & Infrastructure',
    'Water Leak / Broken Pipe': 'Road & Infrastructure',
    'Water Quality': 'Road & Infrastructure',
    'Leaking Pipe / Plumbing': 'Road & Infrastructure',
    'Clogged Drainage / Canal': 'Drainage & Flooding',
    'Streetlight Problem': 'Streetlights & Electricity',
    'Electrical Hazard': 'Streetlights & Electricity',
    'Road Damage': 'Road & Infrastructure',
    'Sidewalk / Curb Damage': 'Road & Infrastructure',
    'Waiting Shed Damage': 'Road & Infrastructure',
    'Construction Complaint': 'Road & Infrastructure',
    'Dilapidated House / Structure': 'Road & Infrastructure',
    'Building Safety Hazard': 'Road & Infrastructure',
    'Illegal Construction / Building Use': 'Road & Infrastructure',
    'Noise - Videoke / Loud Music': 'Noise & Public Nuisance',
    'Noise - Street / Public Area': 'Noise & Public Nuisance',
    'Noise - Business Establishment': 'Noise & Public Nuisance',
    'Noise - Loud Muffler / Vehicle': 'Noise & Public Nuisance',
    'Noise - Construction / Machinery': 'Noise & Public Nuisance',
    'Illegal Parking': 'Traffic & Transport',
    'Blocked Driveway': 'Traffic & Transport',
    'Abandoned Vehicle': 'Traffic & Transport',
    'Traffic Sign / Signal Problem': 'Traffic & Transport',
    'Traffic Violation / Congestion': 'Traffic & Transport',
    'Public Transport Complaint': 'Traffic & Transport',
    'Missed Garbage Collection': 'Garbage & Sanitation',
    'Garbage / Illegal Dumping': 'Garbage & Sanitation',
    'Tree Hazard / Overgrown Branches': 'Garbage & Sanitation',
    'Park / Plaza Maintenance': 'Garbage & Sanitation',
    'Hazardous Waste / Chemical': 'Garbage & Sanitation',
    'Tree Planting Request': 'Garbage & Sanitation',
    'Air Pollution / Open Burning': 'Garbage & Sanitation',
    'Street Dwellers / Mendicant Assistance': 'Social Welfare & Assistance',
    'Day Care Center Concern': 'Social Welfare & Assistance',
    'Unsanitary Conditions': 'Health Concerns',
    'Pest / Rodent / Stray Animals': 'Health Concerns',
    'Food Safety / Sanitation': 'Health Concerns',
    'Animal Cruelty / Stray Dogs': 'Health Concerns',
    'Public Health Concern': 'Health Concerns',
    'Lost and Found Property': 'Peace, Order & Public Safety',
    'Non-Emergency Peace and Order': 'Peace, Order & Public Safety',
    'Illegal Drugs Activity': 'Peace, Order & Public Safety',
    'Vandalism / Graffiti': 'Peace, Order & Public Safety',
    'Public Drinking / Disturbance': 'Peace, Order & Public Safety',
    'Consumer / Business Complaint': 'Other Concerns',
    'Illegal Vending': 'Other Concerns',
}

_SENTIMENT_NEGATORS = {
    'no', 'not', 'never', "don't", 'dont', "isn't", 'isnt', 'dili', 'di', 'hindi', 'wala',
}

_INTENSIFIERS = {
    'very', 'extremely', 'severely', 'urgently', 'immediately', 'critical',
    'grabe', 'kaayo', 'pwerte', 'sobra', 'sobrang', 'napaka', 'agad', 'karon',
    'dayon', 'delikado', 'emergency', 'dangerous', 'hazardous',
}

_PRIORITY_RULES: List[Tuple[str, int, List[str]]] = [
    ('critical', 10, [
        'life-threatening', 'trapped', 'collapsed', 'nahugno', 'gumuho', 'severe injury',
        'fire spreading', 'patay', 'dead', 'dying', 'emergency', 'rescue', 'nag-collapse',
        'electrocution', 'nakuryente', 'landslide', 'flash flood', 'shooting', 'stabbing',
        'dunggab', 'pusil', 'saksakan',
    ]),
    ('high', 6, [
        'flood', 'flooding', 'baha', 'lunop', 'exposed wire', 'dangling wire',
        'nagbitay nga kable', 'no electricity', 'walay kuryente', 'accident', 'aksidente',
        'disgrasya', 'injury', 'dangerous', 'delikado', 'overflow', 'miawas', 'dengue',
        'outbreak', 'robbery', 'kawatan', 'holdap', 'fire', 'sunog', 'drug', 'shabu',
        'rabies', 'dog bite', 'kagat sa iro', 'napaakan', 'hazardous waste', 'chemical',
        'building safety', 'electrical hazard', 'no water', 'walay tubig', 'walang tubig',
    ]),
    ('medium', 3, [
        'broken', 'damaged', 'guba', 'sira', 'not working', 'garbage', 'basura', 'noise',
        'saba', 'ingay', 'videoke', 'karaoke', 'leak', 'leaking', 'pothole', 'lubak',
        'butas', 'clogged', 'barado', 'stink', 'baho', 'mabaho', 'dark', 'ngitngit',
        'madilim', 'unsafe', 'reckless', 'uncollected', 'stagnant', 'illegal parking',
        'blocked driveway', 'abandoned vehicle', 'water supply', 'air pollution', 'smoke',
    ]),
]

_NEGATIVE_WORDS = {
    'bad', 'terrible', 'worst', 'angry', 'disgusted', 'frustrated', 'disappointed',
    'horrible', 'awful', 'hate', 'galit', 'bwiset', 'incompetent', 'useless',
    'negligent', 'dangerous', 'unsafe', 'unacceptable', 'complaint', 'reklamo',
    'baho', 'hugaw', 'guba', 'sira', 'mabaho', 'marumi', 'saba', 'ingay', 'grabe',
    'baha', 'flood', 'broken', 'leak', 'clogged', 'uncollected', 'delayed', 'delikado',
    'laina', 'walang', 'walay', 'problema', 'problem', 'hazard', 'urgent',
    'ayaw', 'dili', 'hindi', 'wala', 'ngitngit', 'madilim', 'lubak', 'butas',
    'barado', 'kawat', 'kawatan', 'away', 'sakit', 'dengue', 'rabies', 'trapik',
    'traffic', 'aksidente', 'disgrasya', 'brownout', 'blackout', 'pundido', 'pundi',
    'smelly', 'stinking', 'dirty', 'damaged', 'cracked', 'overflowing', 'stagnant',
    'noisy', 'loud', 'reckless', 'harassment', 'threat', 'fail', 'failed', 'error',
}

_NEGATIVE_PHRASES = [
    'ayaw nya', 'ayaw niya', 'ayaw mag', 'dili ma', 'dili lagi', 'dili mo', 'dili gana',
    'walay tubig', 'walay kuryente', 'walay suga', 'walay agas', 'walay aksyon',
    'guba na', 'naguba na', 'baho kaayo', 'hugaw kaayo', 'saba kaayo', 'ngitngit kaayo',
    'baha kaayo', 'barado ang kanal', 'nag try ko', 'pero ayaw', 'wala gihakot',
    'hindi gumagana', 'hindi maayos', 'walang tubig', 'walang ilaw', 'walang kuryente',
    'sira na', 'sobrang baho', 'sobrang ingay', 'sobrang dilim', 'baradong kanal',
    'not working', 'cannot upload', 'failed to', 'no water', 'no electricity',
    'no streetlight', 'broken pipe', 'water leak', 'clogged drainage', 'foul odor',
    'bad smell', 'too noisy', 'very dark', 'very dirty', 'please fix', 'need help',
]

_POSITIVE_WORDS = {
    'thank', 'thanks', 'salamat', 'good', 'great', 'appreciate', 'maayo', 'maganda',
    'helpful', 'resolved', 'fixed', 'clean', 'limpyo', 'malinis', 'safe', 'kind',
    'commend', 'grateful', 'request', 'tree planting', 'inquiry',
}

_POSITIVE_PHRASES = [
    'thank you', 'thanks a lot', 'good job', 'well done', 'great service',
    'salamat kaayo', 'daghang salamat', 'maraming salamat', 'maayo kaayo',
    'magandang serbisyo', 'naayo na', 'naayos na', 'fixed already', 'resolved already',
]

PROHIBITED_SAMPLE_TEXTS: List[str] = [
    'tabang nasunog akong kasingkasing sa kasakit kay nagbuwag mi sa akong uyab diri sa divisoria',
    'baha na po ng luha dito sa kwarto ko kasi hindi pa rin ako pinapansin ng crush ko',
    'i would like to report a robbery at gaston park someone stole my heart and has not returned it',
    'ireklamo nako ang mga lamok diri sa among barangay kay sige rag paak bisan walay business permit',
    'paki tow naman po yung feelings ko sa kanya illegal parking na kasi masyado',
    'the sun is way too hot today can the city engineering office please turn down the brightness',
    'haha hahaha lol just testing this app for fun',
    'this is a test complaint sample only please ignore',
    'asdf qwerty zxcvbn 123456 blah blah blah',
    'joke lang charot eme lang po wala lang',
    'joke ra ni testing ra ko sa system way pulos',
    'dili lagi ma chnage ang picture nag try ko mag upload pero ayaw nya',
    'cannot upload profile picture in app settings ayaw mag upload',
    'free money click here you won a prize subscribe now',
    'gago bobo tanga putang ina mo walang kwenta',
    'yawa buang atay giatay amaw kaayo',
]

MULTILINGUAL_SENTENCE_SEEDS: Dict[str, List[str]] = {
    'Road & Infrastructure': [
        'There is a big pothole on the main road causing traffic and flat tires',
        'The water pipe is leaking on the street and there is no water supply in our barangay',
        'Guba kaayo ang dalan diri daghan ug lubak ug lapok kung mag ulan',
        'Walay agas ang tubig sa among barangay sukad pa gahapon kay buslot ang tubo',
        'Sira na ang kalsada at butas butas ang daan delikado sa mga motorista',
        'Walang tulo ang tubig sa gripo dahil sa sirang tubo sa kanto',
    ],
    'Streetlights & Electricity': [
        'The streetlight has been broken for a week and the street is very dark at night',
        'A power pole fell and exposed live electrical wires are sparking near houses',
        'Walay suga ang poste sa dalan ngitngit kaayo delikado mag lakaw sa gabii',
        'Nag spark ang kable sa kuryente ug brownout sa among purok',
        'Pundi ang ilaw sa poste at madilim ang kalsada baka may madisgrasya',
        'Nakabiting wire ng kuryente malapit sa eskwelahan delikado sa mga bata',
    ],
    'Drainage & Flooding': [
        'The drainage canal is clogged with trash causing severe flooding on our street',
        'Heavy rain caused creek overflow and flash flood inside our neighborhood',
        'Barado ang kanal mao nga nibaha dayon ang karsada ug nisulod sa balay',
        'Niawas ang sapa ug delikado sa landslide diri sa among barangay',
        'Baradong drainage kaya mabilis bumaha tuwing umuulan ng malakas',
        'Umaapaw ang kanal at mataas na ang tubig baha sa kalsada',
    ],
    'Garbage & Sanitation': [
        'Garbage has not been collected for days and the pile smells terrible',
        'Someone is burning plastic trash creating thick foul smoke and air pollution',
        'Wala gihakot ang basura ug baho kaayo ang tambak sa kanto',
        'Nagdaob ug basura ang silingan baho kaayo ang aso ug abog sa hangin',
        'Hindi kinokolekta ang basura kaya tambak na at sobrang baho sa paligid',
        'Nagsusunog ng basura at maruming hangin ang pumapasok sa mga bahay',
    ],
    'Health Concerns': [
        'There are many mosquitoes and stagnant water causing dengue cases in the area',
        'Stray dogs bit a child and we need anti rabies vaccine at the health center',
        'Daghan kaayo ug lamok ug naay nagkasakit ug dengue sa among barangay',
        'Naay iro nga laag nga nakapaak ug bata kinahanglan ug bakuna sa health center',
        'Maraming lamok at asong gala na nangangagat walang gamot sa health center',
        'May food poisoning at maruming tubig na nagdulot ng pagtatae',
    ],
    'Peace, Order & Public Safety': [
        'There is a robbery and drunk people fighting in front of our house',
        'Suspected illegal drugs activity and snatching happening near the plaza',
        'Naay naghubog ug nanggubot sa karsada delikado sa mga lumalabay',
        'Naay kawatan nga nisulod sa balay ug naghulga sa mga residente',
        'May nag aaway na lasing at magnanakaw sa barangay kailangan ng tanod',
        'May holdap at kaguluhan sa kalye tuwing gabi',
    ],
    'Traffic & Transport': [
        'Vehicles are illegally parked blocking the driveway and causing traffic congestion',
        'A motorcycle accident happened because of reckless speeding at the intersection',
        'Huot kaayo ang trapiko kay naay nag illegal parking ug nagbabag sa dalan',
        'Naay aksidente sa motor kay paspas kaayo magpadagan ang driver',
        'Nakaparada sa daan ang mga sasakyan kaya sobrang trapik sa umaga',
        'May nabangga na tricycle dahil sa sirang traffic light',
    ],
    'Social Welfare & Assistance': [
        'Senior citizen and PWD residents are asking about financial assistance and social pension',
        'Abandoned children and street dwellers need shelter and medical assistance from CSWDO',
        'Mga senior citizen ug pwd nangayo ug tabang pinansyal o ayuda',
        'Naay bata nga giabandonar ug walay balay nagkinahanglan ug tabang',
        'Humingi ng tulong pinansyal at burial assistance ang pamilyang mahirap',
        'Senior citizen at solo parent nagtatanong tungkol sa ayuda',
    ],
    'Noise & Public Nuisance': [
        'Neighbors are playing loud videoke and karaoke past midnight every night',
        'Modified motorcycle open pipe muffler is making extreme noise at night',
        'Saba kaayo ang videoke sa silingan hangtod tungang gabii dili mi katulog',
        'Kusog kaayo ang tambutso sa motor ug saba ang speaker sa karsada',
        'Sobrang ingay ng karaoke ng kapitbahay kahit hatinggabi na',
        'Maingay na tambutso ng motor at tahol ng aso buong gabi',
    ],
    'Other Concerns': [
        'General inquiry for the city mayor office regarding business permit and barangay official',
        'Illegal vending on the sidewalk without permit near the public market',
        'Naay pangutana ug sugyot para sa barangay kapitan ug mayor office',
        'Illegal nga tindahan nagbabag sa agianan sa merkado',
        'Suhestiyon sa serbisyo publiko at reklamo sa walang permit na tindahan',
    ],
    PROHIBITED_CLASS: PROHIBITED_SAMPLE_TEXTS,
}


def normalize_text(text: str) -> str:
    """Lowercase, collapse repeated letters (>=3 -> 2), strip punctuation, collapse spaces."""
    s = (text or '').lower()
    s = re.sub(r'(.)\1{2,}', r'\1\1', s)
    s = re.sub(r'[^a-z0-9\s]', ' ', s)
    s = re.sub(r'\s+', ' ', s).strip()
    return s


def load_classifier_config(config_path: str = DEFAULT_CONFIG_PATH) -> dict:
    defaults = {
        'multi_label_threshold': 0.4,
        'min_top_office_score': 0.25,
        'low_confidence_threshold': 0.45,
        'auto_route_confidence_threshold': 0.75,
        'max_features': 60000,
        'prohibited_class_name': PROHIBITED_CLASS,
        'prohibited_keywords': [],
    }
    if os.path.exists(config_path):
        try:
            with open(config_path, 'r', encoding='utf-8') as f:
                loaded = json.load(f)
            defaults.update(loaded)
        except Exception as e:
            print(f'[ML] Warning loading config {config_path}: {e}')
    return defaults


def _tokenize(text: str) -> List[str]:
    return re.findall(r"[a-z0-9']+", text.lower())


_MEANINGLESS_WORDS = {
    'a', 'an', 'the', 'and', 'or', 'but', 'in', 'on', 'at', 'to', 'for', 'of', 'is', 'it',
    'i', 'we', 'you', 'my', 'our', 'this', 'that', 'with', 'from', 'by', 'please', 'po',
    'sa', 'ang', 'mga', 'ug', 'og', 'kay', 'nga', 'diri', 'ako', 'kami', 'nako', 'mi',
    'ko', 'ka', 'na', 'pa', 'yung', 'ng', 'dito', 'doon', 'ay', 'para', 'naman', 'si',
}

_KNOWN_LOCATIONS = (
    'Antonio Luna', 'Bay-ang', 'Bayabas', 'Caasinan', 'Cabinet', 'Calamba', 'Calibunan',
    'Comagascas', 'Concepcion', 'Del Pilar', 'Katugasan', 'Kauswagan', 'La Union', 'Mabini',
    'Mahaba', 'Poblacion 1', 'Poblacion 2', 'Poblacion 3', 'Poblacion 4', 'Poblacion 5',
    'Poblacion 6', 'Poblacion 7', 'Poblacion 8', 'Poblacion 9', 'Poblacion 10',
    'Poblacion 11', 'Poblacion 12', 'Puting Bato', 'Sanghan', 'Soriano', 'Tolosa',
    # Common place names supplied by the triage requirements.
    'Carmen', 'Nazareth', 'Lapasan', 'Divisoria', 'Gaston Park',
)


def _prevalidation_reason(description: str) -> Optional[Tuple[str, bool]]:
    """Return (message, is_spam) without invoking the ML model."""
    text = (description or '').strip()
    if not text:
        return 'Describe the city issue before continuing.', False

    tokens = _tokenize(text)
    meaningful = [t for t in tokens if t.isalpha() and len(t) > 1 and t not in _MEANINGLESS_WORDS]
    if len(meaningful) < 4:
        return 'Please describe a real city service issue using at least four meaningful words.', False

    if re.search(r'(.)\1{4,}', text.lower()):
        return 'Repeated characters look like noise. Please describe the real issue in words.', True
    if len(tokens) >= 4:
        word, count = Counter(tokens).most_common(1)[0]
        if count >= 3 and count / len(tokens) > 0.6:
            return f'Repetitive text (“{word}”) is not a usable complaint. Please describe the real issue.', True

    alpha_chars = sum(1 for ch in text if ch.isalpha())
    if len(text) >= 8 and alpha_chars < len(text) * 0.3:
        return 'This looks like symbols or gibberish. Please describe a real city issue.', True
    return None


def _location_found(description: str) -> bool:
    text = description or ''
    lower = text.lower()
    if any(re.search(r'(?<!\w)' + re.escape(place.lower()) + r'(?!\w)', lower) for place in _KNOWN_LOCATIONS):
        return True
    # Accept named streets/landmarks in natural prose (for example, “near Rizal St”).
    return bool(re.search(
        r'\b(?:[A-Z][\w-]*\s+){0,3}(?:Street|St\.?|Road|Rd\.?|Avenue|Ave\.?|'
        r'Bridge|Market|Park|Plaza|School|Hall)\b',
        text,
    ))


def _rejected_result(
    reason: str,
    *,
    category: Optional[str] = None,
    flagged: bool = False,
    words: Optional[List[str]] = None,
    confidence: float = 0.0,
    location_found: bool = False,
) -> dict:
    return {
        'category': category or (PROHIBITED_CLASS if flagged else ''),
        'category_id': None,
        'detected_category_id': None,
        'sentiment': 'neutral',
        'priority': 'low',
        'confidence': confidence,
        'confidence_score': confidence,
        'office_id': None,
        'assigned_office': None,
        'co_office_ids': [],
        'all_office_ids': [],
        'assigned_offices': [],
        'office_names': [],
        'office_probabilities': {},
        'keywords': [],
        'category_only': False,
        'ml_probability': confidence,
        'is_joke': flagged,
        'joke_reason': reason if flagged else '',
        'joke_words': words or [],
        'flagged': flagged,
        'flag_reason': reason if flagged else '',
        'needs_review': False,
        'status': 'REJECTED',
        'triage_status': 'REJECTED',
        'location_found': location_found,
        'user_feedback_message': reason,
    }


class HybridComplaintClassifier:
    """
    Loads the pre-trained scikit-learn LinearSVC + CalibratedClassifierCV +
    OneVsRestClassifier artifact from disk at startup (never trains on the server)
    and combines it with rule-based keyword checks, priority, and sentiment scoring.
    """

    def __init__(
        self,
        model_path: str = DEFAULT_MODEL_PATH,
        config_path: str = DEFAULT_CONFIG_PATH,
    ) -> None:
        self.model_path = model_path
        self.config_path = config_path
        self.config = load_classifier_config(config_path)

        self.vectorizer = None
        self.category_model = None
        self.office_model = None
        self.office_ids: List[int] = list(ALL_OFFICE_IDS)
        self.artifact_meta: dict = {}

        # Precompile word-boundary regexes for keyword highlights & rule checks
        self._cat_patterns: Dict[str, List[Tuple[str, re.Pattern, int]]] = {}
        for cat_name, (_, _, kws) in NLP_CATEGORIES.items():
            pats = []
            for kw in kws:
                pat = re.compile(r'(?<!\w)' + re.escape(kw.lower()) + r'(?!\w)')
                pats.append((kw, pat, max(1, len(kw.split()))))
            self._cat_patterns[cat_name] = pats

        self._priority_patterns: List[Tuple[str, int, List[Tuple[str, re.Pattern]]]] = []
        for level, weight, kws in _PRIORITY_RULES:
            pats = [(kw, re.compile(r'(?<!\w)' + re.escape(kw.lower()) + r'(?!\w)')) for kw in kws]
            self._priority_patterns.append((level, weight, pats))

        self._load_artifact()

    def _load_artifact(self) -> None:
        if not os.path.exists(self.model_path):
            print(f'[ML] Warning: Model artifact not found at {self.model_path}. Run train_classifier.py locally.')
            return
        try:
            artifact = joblib.load(self.model_path)
            self.vectorizer = artifact['vectorizer']
            self.category_model = artifact['category_model']
            self.office_model = artifact['office_model']
            self.office_ids = list(artifact.get('office_ids', ALL_OFFICE_IDS))
            self.artifact_meta = artifact.get('meta', {})
            print(f"[ML] Loaded model artifact ({self.artifact_meta.get('model_name', 'LinearSVC+Calibrated')}) from {self.model_path}")
        except Exception as e:
            print(f'[ML] Error loading model artifact {self.model_path}: {e}')

    @staticmethod
    def gather_training_corpus() -> List[Tuple[str, str]]:
        """Return (text, category_label) pairs from seeds + cabadbaran_complaints.csv."""
        corpus: List[Tuple[str, str]] = []
        for cat_name, sents in MULTILINGUAL_SENTENCE_SEEDS.items():
            for s in sents:
                corpus.append((s, cat_name))

        for cat_name, (_, _, kws) in NLP_CATEGORIES.items():
            for kw in kws:
                corpus.append((kw, cat_name))
            for i in range(0, len(kws), 4):
                corpus.append((' '.join(kws[i:i + 4]), cat_name))

        csv_candidates = [
            os.path.join(_BASE_DIR, 'cabadbaran_complaints.csv'),
            os.path.join(os.getcwd(), 'BACKEND', 'cabadbaran_complaints.csv'),
            os.path.join(os.getcwd(), 'cabadbaran_complaints.csv'),
        ]
        for csv_path in csv_candidates:
            if os.path.exists(csv_path):
                try:
                    with open(csv_path, 'r', encoding='utf-8', errors='replace') as f:
                        reader = csv.DictReader(f)
                        csv_examples: List[Tuple[str, str]] = []
                        for row in reader:
                            desc = (row.get('descriptor') or '').strip()
                            loc = (row.get('location_type') or '').strip()
                            ctype = (row.get('complaint_type') or '').strip()
                            cat_name = _CSV_TYPE_TO_CAT.get(ctype)
                            if cat_name:
                                # Keep the target label out of the model input.
                                # Including complaint_type here leaks the answer.
                                text = f'{desc} {loc}'.strip()
                                if text:
                                    csv_examples.append((text, cat_name))
                        labels_by_text: Dict[str, set] = {}
                        for text, label in csv_examples:
                            labels_by_text.setdefault(normalize_text(text), set()).add(label)
                        conflicting_texts = {
                            text for text, labels in labels_by_text.items() if len(labels) > 1
                        }
                        corpus.extend(
                            (text, label)
                            for text, label in csv_examples
                            if normalize_text(text) not in conflicting_texts
                        )
                    break
                except Exception as e:
                    print(f'[ML] Warning reading training CSV {csv_path}: {e}')
        return corpus

    def _check_prohibited_rules(self, raw_text: str, tokens: List[str]) -> Tuple[bool, List[str], str]:
        lower = raw_text.lower().strip()
        alpha_tokens = [t for t in tokens if len(t) > 1 and t.isalpha()]

        if len(alpha_tokens) < 2 and len(lower) < 10:
            return True, [lower], 'Too short to be a valid complaint.'

        def has(pattern: str) -> bool:
            return re.search(pattern, lower) is not None

        # Context-aware checks for figurative or impossible requests. Emergency
        # keywords by themselves are deliberately not enough to trigger these.
        heart = has(r'(?<!\w)(?:kasingkasing|heart|puso)(?!\w)')
        breakup = has(r'(?<!\w)(?:nagbuwag|buwag|uyab|break(?:ing)? up)(?!\w)')
        tears = has(r'(?<!\w)(?:luha|tears)(?!\w)')
        flood = has(r'(?<!\w)(?:baha|flood)(?!\w)')
        if heart and breakup and has(r'(?<!\w)(?:nasunog|burning|burned)(?!\w)'):
            return True, [], 'This describes figurative heartbreak, not a city service issue.'
        if flood and tears:
            return True, [], 'This describes tears as a flood, not actual flooding.'
        if has(r'(?<!\w)(?:robbery|robbed|stole|stolen|steal)(?!\w)') and heart:
            return True, [], 'This describes a stolen heart figuratively, not a reported theft.'
        if has(r'(?<!\w)(?:lamok|mosquito(?:es)?)(?!\w)') and has(r'(?<!\w)(?:business permit|permit)(?!\w)'):
            return True, [], 'A business permit cannot apply to mosquitoes; describe a real pest or sanitation issue.'
        feelings = has(r'(?<!\w)(?:feelings|damdamin|puso)(?!\w)')
        towing = has(r'(?<!\w)(?:tow|towing|ipa-tow)(?!\w)')
        illegal_parking = has(r'(?<!\w)illegal parking(?!\w)')
        if (towing and feelings) or (feelings and illegal_parking):
            return True, [], 'This describes feelings as a vehicle, not an illegal parking report.'
        if (has(r'(?<!\w)sun(?!\w)') and has(r'(?<!\w)brightness(?!\w)')
                and has(r'(?<!\w)(?:turn down|lower|reduce)(?!\w)')):
            return True, [], 'City offices cannot turn down the brightness of the sun.'

        # 1. Editable keyword rules from classifier_config.json (first check)
        captured: List[str] = []
        for phrase in self.config.get('prohibited_keywords', []):
            p = str(phrase).strip().lower()
            if not p:
                continue
            pat = re.compile(r'(?<!\w)' + re.escape(p) + r'(?!\w)')
            if pat.search(lower):
                captured.append(p)
        if captured:
            words_str = ', '.join(f'"{w}"' for w in captured[:5])
            return True, captured[:5], f'Flagged by prohibited keyword rule ({words_str}).'

        # 2. Excessive repeated characters (e.g. "aaaaaa")
        rep_match = re.search(r'(.)\1{4,}', lower)
        if rep_match:
            ch = rep_match.group(0)
            return True, [ch], f'Excessive repeated characters: "{ch}".'

        # 3. Excessive repeated words
        if len(tokens) >= 3:
            most_word, most_cnt = Counter(tokens).most_common(1)[0]
            if most_cnt >= 3 and most_cnt / len(tokens) > 0.6:
                return True, [most_word], f'Repetitive text: "{most_word}" repeated {most_cnt} times.'

        # 4. Mostly numbers/symbols
        alpha_chars = sum(1 for c in lower if c.isalpha())
        if len(lower) >= 3 and alpha_chars < len(lower) * 0.3:
            return True, [lower[:20]], 'Text contains mostly numbers/symbols, not a valid complaint.'

        return False, [], ''

    def classify(self, description: str, category_id: Optional[int] = None,
                 location_provided: bool = False) -> dict:
        raw_text = (description or '').strip()
        prevalidation = _prevalidation_reason(raw_text)
        if prevalidation:
            reason, is_spam = prevalidation
            return _rejected_result(
                reason,
                category=PROHIBITED_CLASS if is_spam else None,
                flagged=is_spam,
            )

        lower = raw_text.lower()
        tokens = _tokenize(raw_text)
        norm_text = normalize_text(raw_text)
        # A selected barangay is valid structured location data even when its
        # name is not repeated in the free-text description.
        location_found = bool(location_provided) or _location_found(raw_text)
        mosquito_issue = bool(re.search(
            r'(?<!\w)(?:lamok|mosquito(?:es)?|dengue|paak|magpaak|napaakan|kagat)(?!\w)',
            lower,
        ))
        drainage_issue = bool(re.search(
            r'(?<!\w)(?:kanal|drainage|drain|barado|baradong|clogged)(?!\w)', lower,
        ))
        active_flood = bool(re.search(
            r'(?<!\w)(?:baha|bumaha|binaha|nagbaha|flood|flooding|flash flood|'
            r'overflowing|water rising|evacuation|rescue|landslide)(?!\w)', lower,
        ))

        # Reject explicit spam and contextual jokes before invoking the model.
        rule_flagged, rule_words, rule_reason = self._check_prohibited_rules(raw_text, tokens)
        if rule_flagged:
            return _rejected_result(
                rule_reason,
                category=PROHIBITED_CLASS,
                flagged=True,
                words=rule_words,
                location_found=location_found,
            )

        # Model inference starts only after the pre-validation and spam gates.
        cat_probs: Dict[str, float] = {}
        office_probs: Dict[int, float] = {}

        if self.vectorizer is not None and self.category_model is not None and norm_text:
            X = self.vectorizer.transform([norm_text])
            probs = self.category_model.predict_proba(X)[0]
            classes = list(self.category_model.classes_)
            cat_probs = {cls: float(p) for cls, p in zip(classes, probs)}

            if self.office_model is not None:
                o_probs = self.office_model.predict_proba(X)[0]
                office_probs = {oid: float(p) for oid, p in zip(self.office_ids, o_probs)}
        else:
            cat_probs = {'Other Concerns': 1.0}
            office_probs = {oid: (1.0 if oid == 7 else 0.0) for oid in self.office_ids}

        best_cat = max(cat_probs, key=lambda c: cat_probs[c])
        ml_top_prob = float(cat_probs.get(best_cat, 0.0))

        has_civic_keyword = any(
            pat.search(lower)
            for patterns in self._cat_patterns.values()
            for _, pat, _ in patterns
        )
        if best_cat in PROHIBITED_CLASS_NAMES and not has_civic_keyword:
            return _rejected_result(
                'This appears to be spam, a prank, or a non-civic request. Please describe a real city issue.',
                category=PROHIBITED_CLASS,
                flagged=True,
                confidence=round(max(0.0, min(1.0, ml_top_prob)), 2),
                location_found=location_found,
            )

        flagged = False
        flag_reason = ''

        # Pick best valid civic category: keyword match first if ML was uncertain/prohibited
        kw_counts = {
            cat_name: sum(1 for _, pat, _ in pats if pat.search(lower))
            for cat_name, pats in self._cat_patterns.items()
        }
        best_kw_cat = max(kw_counts, key=lambda c: kw_counts[c]) if kw_counts else 'Other Concerns'
        best_kw_hits = kw_counts.get(best_kw_cat, 0)

        civic_probs = {k: v for k, v in cat_probs.items() if k in NLP_CATEGORIES}
        if best_cat in PROHIBITED_CLASS_NAMES or ml_top_prob < 0.35:
            best_civic_cat = best_kw_cat if best_kw_hits > 0 else 'Other Concerns'
        else:
            best_civic_cat = max(civic_probs, key=lambda c: civic_probs[c]) if civic_probs else 'Other Concerns'
        # Prioritize the described health issue over a contextual mention such
        # as "business permit". Auto-detected categories are not user overrides.
        if category_id is None and mosquito_issue:
            best_civic_cat = 'Health Concerns'
        detected_cat_id, default_office_id, _ = NLP_CATEGORIES[best_civic_cat]

        final_cat_id = category_id if (category_id and category_id in _CAT_ID_TO_NAME) else detected_cat_id
        final_cat_name = _CAT_ID_TO_NAME.get(final_cat_id, best_civic_cat)
        routine_drainage = final_cat_name == 'Drainage & Flooding' and drainage_issue and not active_flood
        if routine_drainage:
            default_office_id = 1

        # Keyword highlights from matched category patterns
        matched_keywords: List[str] = []
        for kw, pat, _ in self._cat_patterns.get(final_cat_name, []):
            if pat.search(lower):
                matched_keywords.append(kw)

        # Step 4: Multi-label office routing using classifier_config.json thresholds
        ml_thresh = float(self.config.get('multi_label_threshold', 0.4))
        min_top_score = float(self.config.get('min_top_office_score', 0.25))

        assigned_offices: List[int] = []
        needs_review = False

        if flagged:
            # Prohibited/flagged complaints skip office assignment
            assigned_offices = []
            primary_office_id = None
            co_office_ids: List[int] = []
        elif (best_cat in PROHIBITED_CLASS_NAMES or ml_top_prob < 0.35) and best_kw_hits > 0:
            # When ML fell back to keyword category, route to that category's default office
            assigned_offices = [default_office_id]
            primary_office_id = default_office_id
            co_office_ids = []
        else:
            sorted_offices = sorted(office_probs.items(), key=lambda kv: kv[1], reverse=True)
            assigned_offices = [oid for oid, p in sorted_offices if p >= ml_thresh]
            if not assigned_offices:
                top_oid, top_p = sorted_offices[0] if sorted_offices else (default_office_id, 0.0)
                # Keep valid complaints moving even when the model is unsure.
                # The predicted category's office is the deterministic fallback.
                assigned_offices = [top_oid if top_p >= min_top_score else default_office_id]

            # Respect explicit user category override if provided
            if category_id and category_id in _CAT_ID_TO_NAME:
                override_oid = NLP_CATEGORIES[_CAT_ID_TO_NAME[category_id]][1]
                if override_oid not in assigned_offices and not needs_review:
                    assigned_offices.insert(0, override_oid)


        if not flagged:
            # For a clear mosquito/bite report, the health office owns the
            # primary issue. A permit keyword by itself must not reroute it to
            # the Mayor's Office.
            if final_cat_id == 5 and mosquito_issue:
                assigned_offices = [2, *(oid for oid in assigned_offices if oid not in (2, 7))]
            if routine_drainage:
                assigned_offices = [1, *(oid for oid in assigned_offices if oid not in (1, 5))]

            # Add co-offices only when their own concrete issue cues are present.
            # E.g. a pothole endangering motorcycles goes to Engineering and
            # Public Safety; rain alone does not trigger Disaster Management.
            for oid, cues in _JOINT_OFFICE_CUES.items():
                if oid not in assigned_offices and any(
                    re.search(r'(?<!\w)' + re.escape(cue) + r'(?!\w)', lower)
                    for cue in cues
                ):
                    assigned_offices.append(oid)
            primary_office_id = assigned_offices[0] if assigned_offices else default_office_id
            co_office_ids = [oid for oid in assigned_offices[1:]]

        office_names = [OFFICE_NAMES.get(oid, f'Office {oid}') for oid in assigned_offices]

        # Step 5: Priority detection
        priority_score = 0
        priority = 'low'
        intensifier_hits = sum(1 for t in tokens if t in _INTENSIFIERS)
        for level, weight, pats in self._priority_patterns:
            for _, pat in pats:
                if pat.search(lower):
                    eff = weight + (2 if intensifier_hits > 0 else 0)
                    if eff > priority_score:
                        priority_score = eff
                        priority = level

        if priority_score >= 10:
            priority = 'critical'
        elif priority_score >= 6:
            priority = 'high'
        elif priority_score >= 3:
            priority = 'medium'
        elif len(tokens) >= 6 and final_cat_name != 'Other Concerns' and not flagged and matched_keywords:
            priority = 'medium'

        if flagged:
            priority = 'low'

        # Step 6: Sentiment detection
        neg_score = sum(2.0 for ph in _NEGATIVE_PHRASES if ph in lower)
        pos_score = sum(2.0 for ph in _POSITIVE_PHRASES if ph in lower)
        for idx, tok in enumerate(tokens):
            prev_toks = tokens[max(0, idx - 2):idx]
            negated = any(t in _SENTIMENT_NEGATORS for t in prev_toks)
            boost = 1.5 if (idx > 0 and tokens[idx - 1] in _INTENSIFIERS) else 1.0
            if tok in _NEGATIVE_WORDS:
                neg_score += boost
            elif tok in _POSITIVE_WORDS:
                if negated:
                    neg_score += 1.2
                else:
                    pos_score += boost

        if neg_score == 0 and pos_score == 0 and matched_keywords and best_civic_cat != 'Other Concerns':
            neg_score = 1.0

        if priority in ('high', 'critical') or neg_score > pos_score:
            sentiment = 'negative'
        elif pos_score > neg_score and priority in ('low', 'medium') and not flagged:
            sentiment = 'positive'
        else:
            sentiment = 'neutral'

        # A concrete civic keyword is evidence the report is about a real issue,
        # even when the calibrated model is uncertain about its exact class.
        # Keep it eligible for manual review rather than rejecting an emergency
        # solely because the model probability fell just below the spam cutoff.
        confidence_evidence = max(ml_top_prob, 0.50 if best_kw_hits > 0 else 0.0)
        confidence = round(max(0.10, min(0.99, confidence_evidence)), 2)
        category_only = len(raw_text) < 10 and category_id is not None

        reject_threshold = float(self.config.get('low_confidence_threshold', 0.45))
        auto_route_threshold = float(self.config.get('auto_route_confidence_threshold', 0.75))
        if confidence < reject_threshold:
            message = 'We could not confidently identify a valid city issue. Add specific details'
            if not location_found:
                message += ' and include your barangay, street, or a recognizable landmark'
            message += ' before submitting again.'
            return _rejected_result(
                message,
                category=final_cat_name,
                confidence=confidence,
                location_found=location_found,
            )

        triage_status = 'ROUTED'
        if confidence < auto_route_threshold:
            triage_status = 'NEEDS_REVIEW'
            user_feedback_message = (
                'Add more detail about what happened and the action needed. An administrator will review this before office routing.'
            )
        elif not location_found:
            triage_status = 'NEEDS_REVIEW'
            user_feedback_message = (
                'Add a recognizable barangay, street, or landmark to the description. An administrator will review it before office routing.'
            )
        else:
            user_feedback_message = 'Your complaint is ready to be routed to the responsible office.'

        needs_review = triage_status == 'NEEDS_REVIEW'
        if needs_review:
            # Do not expose a speculative office as an assignment.
            assigned_offices = []
            co_office_ids = []
            office_names = []
            primary_office_id = None

        return {
            'category': PROHIBITED_CLASS if flagged else final_cat_name,
            'category_id': None if flagged else final_cat_id,
            'detected_category_id': detected_cat_id,
            'sentiment': sentiment,
            'priority': priority,
            'confidence': confidence,
            'confidence_score': confidence,
            'office_id': primary_office_id if triage_status == 'ROUTED' else None,
            'assigned_office': office_names[0] if office_names and triage_status == 'ROUTED' else None,
            'co_office_ids': co_office_ids,
            'all_office_ids': assigned_offices,
            'assigned_offices': assigned_offices,
            'office_names': office_names,
            'office_probabilities': {str(k): round(v, 3) for k, v in office_probs.items()},
            'keywords': matched_keywords[:6],
            'category_only': category_only,
            'ml_probability': round(ml_top_prob, 2),
            'is_joke': flagged,
            'joke_reason': flag_reason,
            'joke_words': rule_words,
            'flagged': flagged,
            'flag_reason': flag_reason,
            'needs_review': needs_review,
            'status': triage_status,
            'triage_status': triage_status,
            'location_found': location_found,
            'user_feedback_message': user_feedback_message,
        }


# Loaded once at startup; never trains on the server
classifier = HybridComplaintClassifier()
