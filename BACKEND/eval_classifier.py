"""
Evaluation script for Cabadbaran CitizenSense complaint classifier.

Compares LinearSVC (CalibratedClassifierCV) against Multinomial Naive Bayes,
Logistic Regression, and a small MLPClassifier on the same stratified held-out
split, tuning C by macro F1 and saving full metrics + confusion matrix +
multilingual manual test samples to eval_result.txt.
"""

from __future__ import annotations

import os
import warnings
from io import StringIO

import numpy as np
from sklearn.calibration import CalibratedClassifierCV
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import (
    accuracy_score,
    classification_report,
    confusion_matrix,
    f1_score,
)
from sklearn.model_selection import StratifiedKFold, cross_val_score, train_test_split
from sklearn.multiclass import OneVsRestClassifier
from sklearn.naive_bayes import MultinomialNB
from sklearn.neural_network import MLPClassifier
from sklearn.preprocessing import MultiLabelBinarizer
from sklearn.svm import LinearSVC

from ml_classifier import ALL_OFFICE_IDS, HybridComplaintClassifier
from train_classifier import build_vectorizer, prepare_training_data

warnings.filterwarnings('ignore')

_BASE_DIR = os.path.dirname(os.path.abspath(__file__))
EVAL_OUTPUT_PATH = os.path.join(_BASE_DIR, 'eval_result.txt')

MANUAL_TEST_SAMPLES = [
    ('Cebuano', 'Walay tubig diri sa among barangay sukad pa gahapon kay buslot ang tubo.'),
    ('Tagalog', 'Sira ang streetlight sa kanto at sobrang dilim ng kalsada sa gabi.'),
    ('English', 'Garbage has not been collected for four days and the pile smells terrible.'),
    ('Taglish', 'Barado yung drainage canal kaya nag-flood agad sa street namin.'),
    ('Multi-topic', 'Barado ang kanal mao nga nibaha ug wala gihakot ang basura sa dalan.'),
    ('Prohibited/Invalid', 'dili lagi ma chnage ang picture, nag try ko mag upload pero ayaw nya'),
    ('Prohibited/Joke', 'haha just testing this app charot lang'),
]


def run_evaluation() -> str:
    buf = StringIO()

    def log(msg: str = '') -> None:
        print(msg)
        buf.write(msg + '\n')

    texts, labels, office_lists, counts = prepare_training_data()
    log('=== Cabadbaran CitizenSense Classifier Evaluation ===')
    log('Research basis: Madyatmadja et al. (2023) & Karsana et al. (2023)')
    log(f'Total examples: {len(texts)} | Classes: {len(counts)}')
    log('')
    log('Per-category counts:')
    for k, v in sorted(counts.items(), key=lambda kv: -kv[1]):
        log(f'  {k:32s}: {v}')
    log('')

    # Stratified 80/20 held-out split
    indices = np.arange(len(texts))
    idx_train, idx_test = train_test_split(
        indices, test_size=0.2, random_state=42, stratify=labels,
    )
    X_train_text = [texts[i] for i in idx_train]
    X_test_text = [texts[i] for i in idx_test]
    y_train = [labels[i] for i in idx_train]
    y_test = [labels[i] for i in idx_test]
    off_train = [office_lists[i] for i in idx_train]
    off_test = [office_lists[i] for i in idx_test]

    vectorizer = build_vectorizer(max_features=60000)
    X_train = vectorizer.fit_transform(X_train_text)
    X_test = vectorizer.transform(X_test_text)

    # Tune C for LinearSVC by macro F1 using stratified CV on training set
    skf = StratifiedKFold(n_splits=3, shuffle=True, random_state=42)
    best_c = 1.0
    best_cv_f1 = -1.0
    log('=== Tuning LinearSVC C via 3-Fold Stratified CV (Macro F1) ===')
    for c_val in [0.25, 0.5, 1.0, 2.0]:
        sc = cross_val_score(
            LinearSVC(C=c_val, class_weight='balanced', random_state=42),
            X_train,
            y_train,
            cv=skf,
            scoring='f1_macro',
        )
        m_f1 = float(np.mean(sc))
        log(f'  C={c_val:<4} -> CV Macro F1 = {m_f1:.4f}')
        if m_f1 > best_cv_f1:
            best_cv_f1 = m_f1
            best_c = c_val
    log(f'Selected C = {best_c}')
    log('')

    models = [
        ('LinearSVC (balanced) + CalibratedCV [Primary]', CalibratedClassifierCV(LinearSVC(C=best_c, class_weight='balanced', random_state=42), cv=3)),
        ('MultinomialNB [Baseline]', MultinomialNB(alpha=0.5)),
        ('LogisticRegression (balanced)', LogisticRegression(C=best_c, class_weight='balanced', max_iter=1000, random_state=42)),
        ('Small MLPClassifier (64,)', MLPClassifier(hidden_layer_sizes=(64,), max_iter=30, early_stopping=True, random_state=42)),
    ]

    log('=== Held-Out Test Set Model Comparison (80/20 Stratified Split) ===')
    primary_preds = None
    for name, mdl in models:
        mdl.fit(X_train, y_train)
        preds = mdl.predict(X_test)
        acc = accuracy_score(y_test, preds)
        mf1 = f1_score(y_test, preds, average='macro')
        log(f'  {name:48s} | Accuracy: {acc * 100:6.2f}% | Macro F1: {mf1:.4f}')
        if primary_preds is None:
            primary_preds = preds
    log('')

    sorted_labels = sorted(list(set(labels)))
    log('=== Primary Model Per-Class Precision / Recall / F1 ===')
    log(classification_report(y_test, primary_preds, labels=sorted_labels, digits=4, zero_division=0))

    log('=== Confusion Matrix (rows=true, cols=pred) ===')
    cm = confusion_matrix(y_test, primary_preds, labels=sorted_labels)
    short_names = [lbl[:12] for lbl in sorted_labels]
    log('              ' + ' '.join(f'{s:>12s}' for s in short_names))
    for lbl, row in zip(short_names, cm):
        log(f'{lbl:14s}' + ' '.join(f'{val:12d}' for val in row))
    log('')

    # Multi-label office routing evaluation
    mlb = MultiLabelBinarizer(classes=ALL_OFFICE_IDS)
    Y_off_train = mlb.fit_transform(off_train)
    Y_off_test = mlb.transform(off_test)
    ovr = OneVsRestClassifier(
        CalibratedClassifierCV(LinearSVC(C=best_c, class_weight='balanced', random_state=42), cv=3)
    )
    ovr.fit(X_train, Y_off_train)
    off_probs = ovr.predict_proba(X_test)
    off_preds = (off_probs >= 0.4).astype(int)
    off_macro_f1 = f1_score(Y_off_test, off_preds, average='macro', zero_division=0)
    log(f'=== Multi-Label Office Routing (OneVsRestClassifier, threshold=0.4) ===')
    log(f'  Office Macro F1: {off_macro_f1:.4f}')
    log('')

    # Manual sample tests using the saved joblib artifact
    clf = HybridComplaintClassifier()
    log('=== Manual Multilingual & Multi-Topic Sample Tests ===')
    for lang, sample in MANUAL_TEST_SAMPLES:
        res = clf.classify(sample)
        log(
            f'  [{lang}] "{sample}"\n'
            f'    -> category={res["category"]} | conf={res["confidence"]} | '
            f'offices={res["assigned_offices"]} | flagged={res["flagged"]} '
            f'| needs_review={res["needs_review"]} | priority={res["priority"]} | sentiment={res["sentiment"]}'
        )
        if res['flag_reason']:
            log(f'    -> flag_reason={res["flag_reason"]}')

    out_text = buf.getvalue()
    with open(EVAL_OUTPUT_PATH, 'w', encoding='utf-8') as f:
        f.write(out_text)
    print(f'\n[EVAL] Saved results to {EVAL_OUTPUT_PATH}')
    return out_text


if __name__ == '__main__':
    run_evaluation()
