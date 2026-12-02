"""
Local training script for Cabadbaran CitizenSense.

Run locally whenever training data or corrections change, then commit
BACKEND/model_artifact.joblib so Render loads it once at startup.

Research basis:
- Madyatmadja et al. (2023): Linear SVM (89.2% accuracy on citizen complaints);
  continuous supervised retraining and lightweight data mining over LLMs.
- Karsana et al. (2023): Model comparison by macro F1; multi-label office routing.
"""

from __future__ import annotations

import os
from collections import Counter
from typing import Dict, List, Tuple

import joblib
import numpy as np
from sklearn.calibration import CalibratedClassifierCV
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.metrics import f1_score
from sklearn.model_selection import StratifiedKFold, cross_val_score
from sklearn.multiclass import OneVsRestClassifier
from sklearn.pipeline import FeatureUnion
from sklearn.preprocessing import MultiLabelBinarizer
from sklearn.svm import LinearSVC

from ml_classifier import (
    ALL_OFFICE_IDS,
    DEFAULT_MODEL_PATH,
    NLP_CATEGORIES,
    PROHIBITED_CLASS,
    HybridComplaintClassifier,
    load_classifier_config,
    normalize_text,
)

# Multi-topic / cross-office training examples for OneVsRestClassifier multi-label routing
MULTI_OFFICE_SEEDS: List[Tuple[str, str, List[int]]] = [
    ('Barado ang kanal ug dili moagos ang tubig sa Kauswagan', 'Drainage & Flooding', [1]),
    ('Clogged drainage needs routine clearing in the barangay', 'Drainage & Flooding', [1]),
    ('Aktwal nga baha misulod sa mga balay ug nagkinahanglan og rescue', 'Drainage & Flooding', [5]),
    ('Flash flood water is rising in homes and residents need evacuation', 'Drainage & Flooding', [5]),
    ('Fallen electric pole blocking the road and causing traffic congestion', 'Streetlights & Electricity', [1, 6]),
    ('Natumba ang poste sa kuryente ug nagbabag sa dalan delikado sa trapiko', 'Streetlights & Electricity', [1, 6]),
    ('Stagnant flooded canal with many mosquitoes and dengue cases in barangay', 'Drainage & Flooding', [5, 2]),
    ('Stray dogs biting people and garbage scattered on the street', 'Health Concerns', [2, 3]),
    ('Loud videoke past midnight with drunk people fighting on the street', 'Noise & Public Nuisance', [6]),
    ('Flooded road with deep potholes and broken water pipe near school', 'Road & Infrastructure', [1, 5]),
]


def build_vectorizer(max_features: int = 60000) -> FeatureUnion:
    word_max = max(10000, max_features // 3)
    char_max = max(20000, max_features - word_max)
    return FeatureUnion([
        ('word', TfidfVectorizer(
            ngram_range=(1, 2),
            sublinear_tf=True,
            min_df=2,
            max_features=word_max,
        )),
        ('char', TfidfVectorizer(
            analyzer='char_wb',
            ngram_range=(2, 5),
            sublinear_tf=True,
            min_df=2,
            max_features=char_max,
        )),
    ])


def prepare_training_data(
    extra_records: List[Tuple[str, str, List[int]]] | None = None,
) -> Tuple[List[str], List[str], List[List[int]], Dict[str, int]]:
    raw_corpus = HybridComplaintClassifier.gather_training_corpus()

    texts: List[str] = []
    labels: List[str] = []
    office_lists: List[List[int]] = []

    for text, label in raw_corpus:
        norm = normalize_text(text)
        if not norm:
            continue
        texts.append(norm)
        labels.append(label)
        if label in NLP_CATEGORIES:
            office_lists.append([NLP_CATEGORIES[label][1]])
        else:
            office_lists.append([])

    for text, label, oids in MULTI_OFFICE_SEEDS:
        norm = normalize_text(text)
        if norm:
            texts.append(norm)
            labels.append(label)
            office_lists.append(oids)

    if extra_records:
        for text, label, oids in extra_records:
            norm = normalize_text(text)
            if norm:
                texts.append(norm)
                labels.append(label)
                office_lists.append(oids)

    # Duplicate source records and repeated keyword examples should not give
    # identical text extra weight. Merge office labels for duplicate examples.
    unique_examples: Dict[Tuple[str, str], set[int]] = {}
    for text, label, oids in zip(texts, labels, office_lists):
        unique_examples.setdefault((text, label), set()).update(oids)
    texts = [text for text, _ in unique_examples]
    labels = [label for _, label in unique_examples]
    office_lists = [sorted(oids) for oids in unique_examples.values()]

    counts = Counter(labels)
    print('\n=== Per-Category Training Counts (Before Filtering/Merging) ===')
    for cat, cnt in sorted(counts.items(), key=lambda kv: -kv[1]):
        flag = ' [LOW < 3]' if cnt < 3 else ''
        print(f'  {cat:32s}: {cnt}{flag}')

    # Merge any category with < 3 examples into Other Concerns (and flag it)
    merged_labels: List[str] = []
    for lbl in labels:
        if counts[lbl] < 3 and lbl != PROHIBITED_CLASS:
            print(f'[TRAIN] Merging rare category "{lbl}" ({counts[lbl]} examples) into "Other Concerns".')
            merged_labels.append('Other Concerns')
        else:
            merged_labels.append(lbl)

    return texts, merged_labels, office_lists, dict(Counter(merged_labels))


def train_and_save(
    output_path: str = DEFAULT_MODEL_PATH,
    extra_records: List[Tuple[str, str, List[int]]] | None = None,
) -> dict:
    cfg = load_classifier_config()
    max_features = int(cfg.get('max_features', 60000))
    texts, labels, office_lists, final_counts = prepare_training_data(extra_records)

    vectorizer = build_vectorizer(max_features=max_features)
    X = vectorizer.fit_transform(texts)

    min_class_cnt = min(final_counts.values())
    cv_folds = max(2, min(3, min_class_cnt))

    # Tune C with stratified cross-validation using macro F1
    best_c = 1.0
    best_macro_f1 = -1.0
    # Keep model selection and probability calibration on the same fold count.
    skf = StratifiedKFold(n_splits=cv_folds, shuffle=True, random_state=42)
    for c_val in [0.25, 0.5, 1.0, 2.0]:
        svc = LinearSVC(C=c_val, class_weight='balanced', random_state=42)
        scores = cross_val_score(svc, X, labels, cv=skf, scoring='f1_macro')
        mean_f1 = float(np.mean(scores))
        if mean_f1 > best_macro_f1:
            best_macro_f1 = mean_f1
            best_c = c_val

    print(f'\n[TRAIN] Tuned LinearSVC C={best_c} (CV macro F1={best_macro_f1:.4f}, folds={cv_folds})')

    base_svc = LinearSVC(C=best_c, class_weight='balanced', random_state=42)
    category_model = CalibratedClassifierCV(base_svc, cv=cv_folds)
    category_model.fit(X, labels)

    # Multi-label office router (OneVsRestClassifier)
    mlb = MultiLabelBinarizer(classes=ALL_OFFICE_IDS)
    Y_offices = mlb.fit_transform(office_lists)
    office_base = CalibratedClassifierCV(
        LinearSVC(C=best_c, class_weight='balanced', random_state=42),
        cv=cv_folds,
    )
    office_model = OneVsRestClassifier(office_base)
    office_model.fit(X, Y_offices)

    artifact = {
        'vectorizer': vectorizer,
        'category_model': category_model,
        'office_model': office_model,
        'office_ids': ALL_OFFICE_IDS,
        'meta': {
            'model_name': f'LinearSVC(C={best_c}, balanced)+CalibratedCV+OneVsRest',
            'best_c': best_c,
            'cv_macro_f1': round(best_macro_f1, 4),
            'cv_folds': cv_folds,
            'trained_docs': len(texts),
            'category_counts': final_counts,
        },
    }
    joblib.dump(artifact, output_path, compress=3)
    size_mb = os.path.getsize(output_path) / (1024 * 1024)
    print(f'[TRAIN] Saved model artifact to {output_path} ({size_mb:.2f} MB)')
    return artifact


if __name__ == '__main__':
    train_and_save()
