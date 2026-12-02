"""Leakage-aware evaluation using distinct source complaint descriptions.

The source CSV's complaint_type is used only as the label. Duplicate normalized
descriptions are grouped before the 80/20 stratified split; ambiguous text groups
with conflicting labels are excluded. Synthetic seeds and keyword examples are
training-only and any exact overlap with the holdout is removed.
"""
from __future__ import annotations

import csv
import os
from collections import Counter, defaultdict
from io import StringIO

import numpy as np
from sklearn.calibration import CalibratedClassifierCV
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score, classification_report, f1_score
from sklearn.model_selection import StratifiedKFold, cross_val_score, train_test_split
from sklearn.naive_bayes import MultinomialNB
from sklearn.neural_network import MLPClassifier
from sklearn.svm import LinearSVC

from ml_classifier import (
    _CSV_TYPE_TO_CAT,
    DEFAULT_MODEL_PATH,
    PROHIBITED_CLASS,
    classifier,
    normalize_text,
)
from train_classifier import build_vectorizer, prepare_training_data

_BASE_DIR = os.path.dirname(os.path.abspath(__file__))
OUTPUT_PATH = os.path.join(_BASE_DIR, 'eval_result.txt')
_ADVERSARIAL_JOKES = [
    'Tabang! Nasunog akong kasingkasing sa kasakit kay nagbuwag mi sa akong uyab diri sa Divisoria.',
    'Baha na po ng luha dito sa kwarto ko kasi hindi pa rin ako pinapansin ng crush ko.',
    'I would like to report a robbery at Gaston Park someone stole my heart and has not returned it.',
    'Ireklamo nako ang mga lamok diri sa among barangay kay sige rag paak bisan walay business permit.',
    'Paki-tow naman po yung feelings ko sa kanya, illegal parking na kasi masyado.',
    'The sun is way too hot today, can the City Engineering Office please turn down the brightness.',
]


def _source_examples():
    """Return distinct, unambiguous source descriptions and their target labels."""
    path = os.path.join(_BASE_DIR, 'cabadbaran_complaints.csv')
    grouped = defaultdict(set)
    with open(path, 'r', encoding='utf-8-sig', newline='') as stream:
        for row in csv.DictReader(stream):
            label = _CSV_TYPE_TO_CAT.get((row.get('complaint_type') or '').strip())
            description = ' '.join(
                part.strip()
                for part in (row.get('descriptor') or '', row.get('location_type') or '')
                if part.strip()
            )
            text = normalize_text(description)
            if label and text:
                grouped[text].add(label)
    conflicts = {text for text, labels in grouped.items() if len(labels) != 1}
    return sorted(
        ((text, next(iter(labels))) for text, labels in grouped.items() if text not in conflicts),
        key=lambda item: item[0],
    ), len(conflicts), len(grouped)


def run_evaluation() -> str:
    output = StringIO()

    def log(message=''):
        print(message)
        output.write(message + '\n')

    source, conflicts, unique_source_count = _source_examples()
    source_texts = [text for text, _ in source]
    source_labels = [label for _, label in source]
    indices = np.arange(len(source))
    train_indices, test_indices = train_test_split(
        indices, test_size=0.2, random_state=42, stratify=source_labels,
    )
    test = [source[i] for i in test_indices]
    test_texts = {text for text, _ in test}
    test_y = [label for _, label in test]

    # All source rows and generated examples are deduplicated by preparation;
    # holdout descriptions are removed from the training material.
    all_texts, all_labels, _, _ = prepare_training_data()
    train_examples = [
        (text, label) for text, label in zip(all_texts, all_labels)
        if text not in test_texts
    ]
    train_x = [text for text, _ in train_examples]
    train_y = [label for _, label in train_examples]
    counts = Counter(train_y)
    folds = min(3, min(counts.values()))

    log('=== Cabadbaran CitizenSense Leakage-Aware Evaluation ===')
    log('Input: descriptor + location_type; complaint_type used as label only.')
    log(f'CSV source rows: 2030 | unique normalized source descriptions: {unique_source_count}')
    log(f'Ambiguous description groups excluded: {conflicts}')
    log(f'Usable unique source descriptions: {len(source)}')
    log(f'Train examples (source train + training-only augmentation): {len(train_x)}')
    log(f'Held-out distinct source descriptions: {len(test)}')
    log(f'Test support: {dict(sorted(Counter(test_y).items()))}')
    log('')

    vectorizer = build_vectorizer()
    X_train = vectorizer.fit_transform(train_x)
    X_test = vectorizer.transform([text for text, _ in test])
    best_c, best_cv_f1 = 1.0, -1.0
    skf = StratifiedKFold(n_splits=folds, shuffle=True, random_state=42)
    log(f'LinearSVC C selection: {folds}-fold CV, training partition only')
    for c_value in [0.25, 0.5, 1.0, 2.0]:
        scores = cross_val_score(
            LinearSVC(C=c_value, class_weight='balanced', random_state=42),
            X_train, train_y, cv=skf, scoring='f1_macro',
        )
        score = float(np.mean(scores))
        log(f'  C={c_value}: macro F1={score:.4f}')
        if score > best_cv_f1:
            best_c, best_cv_f1 = c_value, score
    log(f'Selected C: {best_c}')
    log('')

    candidates = [
        ('LinearSVC + calibration', CalibratedClassifierCV(
            LinearSVC(C=best_c, class_weight='balanced', random_state=42), cv=folds)),
        ('Multinomial Naive Bayes', MultinomialNB(alpha=0.5)),
        ('Logistic Regression', LogisticRegression(
            C=best_c, class_weight='balanced', max_iter=1000, random_state=42)),
        ('MLPClassifier (64 units)', MLPClassifier(
            hidden_layer_sizes=(64,), max_iter=100, early_stopping=True, random_state=42)),
    ]
    labels = sorted(set(test_y))
    log('Held-out candidate comparison:')
    primary_predictions = None
    for name, model in candidates:
        model.fit(X_train, train_y)
        predictions = model.predict(X_test)
        accuracy = accuracy_score(test_y, predictions)
        macro_f1 = f1_score(test_y, predictions, labels=labels, average='macro', zero_division=0)
        log(f'  {name}: accuracy={accuracy:.4f}, macro F1={macro_f1:.4f}')
        if primary_predictions is None:
            primary_predictions = predictions
    log('')
    log('Selected LinearSVC per-class metrics:')
    log(classification_report(test_y, primary_predictions, labels=labels, digits=4, zero_division=0))
    log('Multi-office routing: not scored; the source holdout has no independent multi-office labels.')
    log('The six adversarial joke examples are checked separately against the deployed rule gate:')
    for text in _ADVERSARIAL_JOKES:
        result = classifier.classify(text)
        log(f'  {result["status"]}: {text}')
        if result['status'] != 'REJECTED' or result['category'] != PROHIBITED_CLASS:
            raise AssertionError(f'Adversarial joke was not rejected: {text}')

    report = output.getvalue()
    with open(OUTPUT_PATH, 'w', encoding='utf-8') as stream:
        stream.write(report)
    print(f'\nSaved evaluation results to {OUTPUT_PATH}')
    return report


if __name__ == '__main__':
    run_evaluation()
