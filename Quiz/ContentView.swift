//
//  ContentView.swift
//  Quiz
//
//  Created by Shunmugavelu, Vinoth on 3/2/26.
//

import SwiftUI
import AVFoundation
import SwiftData
import CryptoKit
import Speech

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var playerProfiles: [PlayerProfileEntity]

    @State private var gamePhase: GamePhase = .setup

    @State private var selectedSubject: QuizSubject = .mixed
    @State private var selectedDifficulty: QuizDifficulty = .medium
    @State private var selectedTimeLimit: Int = 15
    @State private var numberOfPlayers: Int = 2
    @State private var playerNameInputs: [String] = ["", "", "", ""]
    @State private var isCarModeEnabled: Bool = false

    @State private var players: [Player] = []
    @State private var currentPlayerIndex: Int = 0
    @State private var currentQuestion: QuizQuestion?
    @State private var remainingQuestions: [QuizQuestion] = []
    @State private var questionsAsked: Int = 0

    @State private var secondsRemaining: Int = 30
    @State private var timer: Timer?

    @State private var feedbackTitle: String = ""
    @State private var feedbackMessage: String = ""
    @State private var showEndQuizConfirmation: Bool = false
    @State private var didUserRequestEndQuiz: Bool = false
    @State private var hasSavedCurrentGameScores: Bool = false
    @State private var personalBestMessages: [String: String] = [:]
    @State private var shouldAutoContinueFeedback: Bool = false
    @State private var feedbackCountdownRemaining: Int = 3
    @State private var feedbackProgress: Double = 0
    @State private var feedbackTimer: Timer?
    @State private var hasSyncedSeedOnLaunch: Bool = false
    @State private var isVoiceAnswerModeEnabled: Bool = false
    @State private var isListeningForVoiceAnswer: Bool = false
    @State private var voiceStatusMessage: String = ""

    @State private var speechRecognizer: SFSpeechRecognizer? = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    @State private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    @State private var recognitionTask: SFSpeechRecognitionTask?
    @State private var audioEngine: AVAudioEngine = AVAudioEngine()
    @State private var pendingVoiceStartWorkItem: DispatchWorkItem?

    private let speechSynthesizer = AVSpeechSynthesizer()
    private let seedSignatureKey = "question_bank_seed_signature"

    var body: some View {
        NavigationStack {
            ZStack {
                themeBackground

                Group {
                    switch gamePhase {
                    case .setup:
                        setupView
                    case .leaderboard:
                        leaderboardView
                    case .question:
                        questionView
                    case .feedback:
                        feedbackView
                    case .completed:
                        completedView
                    }
                }
                .padding()
            }
            .navigationTitle("Quiz Master")
            .tint(Theme.accent)
        }
        .onDisappear {
            stopTimer()
            stopFeedbackTimer()
            stopSpeaking()
            stopVoiceRecognition()
            cancelPendingVoiceStart()
        }
        .onAppear {
            guard !hasSyncedSeedOnLaunch else {
                return
            }
            hasSyncedSeedOnLaunch = true
            syncQuestionBankWithSeedIfNeeded()
        }
        .onChange(of: gamePhase) { _, newPhase in
            if newPhase == .feedback, shouldAutoContinueFeedback {
                startFeedbackTimer()
            } else {
                stopFeedbackTimer()
            }

            if newPhase != .question {
                stopVoiceRecognition()
                cancelPendingVoiceStart()
            }
        }
        .onChange(of: isCarModeEnabled) { _, isEnabled in
            if !isEnabled {
                isVoiceAnswerModeEnabled = false
                stopVoiceRecognition()
                cancelPendingVoiceStart()
            }
        }
        .onChange(of: isVoiceAnswerModeEnabled) { _, isEnabled in
            if isEnabled {
                requestVoicePermissions()
            } else {
                stopVoiceRecognition()
                cancelPendingVoiceStart()
            }
        }
        .confirmationDialog("End this quiz?", isPresented: $showEndQuizConfirmation, titleVisibility: .visible) {
            Button("End Quiz", role: .destructive) {
                endQuiz()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("The quiz will only end if you confirm.")
        }
    }

    private var setupView: some View {
        Form {
            Section("Setuop") {
                Picker("Subject", selection: $selectedSubject) {
                    ForEach(QuizSubject.allCases) { subject in
                        Text(subject.rawValue).tag(subject)
                    }
                }

                Picker("Difficulty", selection: $selectedDifficulty) {
                    ForEach(QuizDifficulty.allCases) { difficulty in
                        Text(difficulty.rawValue).tag(difficulty)
                    }
                }

                Picker("Time per question", selection: $selectedTimeLimit) {
                    ForEach([15, 30, 45], id: \.self) { value in
                        Text("\(value) seconds").tag(value)
                    }
                }

                Stepper(value: $numberOfPlayers, in: 1...4) {
                    Text("Players: \(numberOfPlayers)")
                }

                Toggle("Car Mode (Text to Speech)", isOn: $isCarModeEnabled)

                Toggle("Voice Answer Mode", isOn: $isVoiceAnswerModeEnabled)
                    .disabled(!isCarModeEnabled)

                if isCarModeEnabled, isVoiceAnswerModeEnabled {
                    Text(voiceStatusMessage.isEmpty ? "Say: Option 1, Option 2, Option 3, or Option 4" : voiceStatusMessage)
                        .font(.footnote)
                        .foregroundStyle(Theme.subtleText)
                }
            }

            Section("Player Names") {
                ForEach(0..<numberOfPlayers, id: \.self) { index in
                    HStack(spacing: 10) {
                        TextField("Player \(index + 1)", text: $playerNameInputs[index])
#if os(iOS)
                            .textInputAutocapitalization(.words)
#endif

                        Menu {
                            ForEach(savedPlayerNames, id: \.self) { name in
                                Button(name) {
                                    playerNameInputs[index] = name
                                }
                            }
                        } label: {
                            Image(systemName: "person.crop.circle.badge.plus")
                                .foregroundStyle(Theme.accent)
                        }
                        .disabled(savedPlayerNames.isEmpty)
                    }
                }
            }

            Section {
                Button {
                    startGame()
                } label: {
                    Text("Start Quiz")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
            }

            if !allTimeLeaderboard.isEmpty {
                Section("All-Time Leaderboard") {
                    ForEach(allTimeLeaderboard.prefix(6)) { profile in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(profile.name)
                                    .foregroundStyle(Theme.bodyText)
                                Spacer()
                                Text("\(profile.totalPoints) pts")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(Theme.accent)
                            }
                            Text("Ratio: \(ratioText(correct: profile.totalCorrectAnswers, incorrect: profile.totalIncorrectAnswers))")
                                .font(.caption)
                                .foregroundStyle(Theme.subtleText)
                        }
                    }
                }
            }

            Section("Admin") {
                Button("Reload Question Bank") {
                    reloadQuestionBank()
                }
            }
        }
        .modifier(GlassPanel())
#if os(iOS)
        .scrollContentBackground(.hidden)
#endif
    }

    private var leaderboardView: some View {
        VStack(spacing: 16) {
            Text("Leaderboard")
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.titleText)

            List {
                ForEach(sortedPlayersByScore()) { player in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(player.name)
                                .foregroundStyle(Theme.bodyText)
                            Spacer()
                            Text("\(player.score) pts")
                                .fontWeight(.semibold)
                                .foregroundStyle(Theme.accent)
                        }
                        Text("Ratio: \(ratioText(correct: player.correctAnswers, incorrect: player.incorrectAnswers))")
                            .font(.caption)
                            .foregroundStyle(Theme.subtleText)
                    }
                    .listRowBackground(Color.white.opacity(0.75))
                }
            }
            .listStyle(.automatic)

            if let nextPlayer = currentPlayer {
                Text("Next up: \(nextPlayer.name)")
                    .font(.headline)
                    .foregroundStyle(Theme.titleText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Theme.calloutBackground)
                    )
            }

            Button("Start Question \(questionsAsked + 1)") {
                loadNextQuestion()
            }
            .buttonStyle(.borderedProminent)

            Button("End Quiz") {
                showEndQuizConfirmation = true
            }
            .buttonStyle(.bordered)
        }
        .modifier(GlassPanel())
    }

    private var questionView: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let question = currentQuestion, let activePlayer = currentPlayer {
                HStack {
                    Text("Turn: \(activePlayer.name)")
                        .font(.headline)
                        .foregroundStyle(Theme.titleText)
                    Spacer()
                    Text("Time: \(secondsRemaining)s")
                        .font(.headline)
                        .foregroundStyle(secondsRemaining <= 5 ? Theme.warning : Theme.titleText)
                }

                Text("Q\(questionsAsked): \(question.prompt)")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.bodyText)

                ForEach(question.options.indices, id: \.self) { index in
                    Button {
                        submitAnswer(selectedIndex: index)
                    } label: {
                        HStack {
                            Text(question.options[index])
                                .multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.optionBackground(for: index))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.55), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                if isCarModeEnabled {
                    Button("Read Question Again") {
                        speakQuestion(question)
                    }
                    .buttonStyle(.bordered)
                }

                if isCarModeEnabled, isVoiceAnswerModeEnabled {
                    Text(isListeningForVoiceAnswer ? "Listening for your voice answer..." : "Waiting to start voice listening...")
                        .font(.footnote)
                        .foregroundStyle(Theme.subtleText)
                }

                Button("End Quiz") {
                    showEndQuizConfirmation = true
                }
                .buttonStyle(.bordered)
            }
        }
        .modifier(GlassPanel())
    }

    private var feedbackView: some View {
        VStack(spacing: 16) {
            Text(feedbackTitle)
                .font(.title2.bold())
                .foregroundStyle(feedbackTitle == "Correct" ? Theme.success : Theme.warning)

            Text(feedbackMessage)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.bodyText)
                .padding()
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.calloutBackground)
                )

            if let player = currentPlayer {
                Text("\(player.name)'s score: \(player.score)")
                    .font(.headline)
                    .foregroundStyle(Theme.titleText)
            }

            Button {
                continueAfterFeedback()
            } label: {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.30))

                    GeometryReader { geometry in
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Theme.feedbackProgressStart, Theme.feedbackProgressEnd],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geometry.size.width * feedbackProgress)
                    }

                    Text(
                        shouldAutoContinueFeedback
                        ? "Continue (\(feedbackCountdownRemaining))"
                        : "Continue"
                    )
                    .font(.headline)
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .frame(height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            Button("End Quiz") {
                showEndQuizConfirmation = true
            }
            .buttonStyle(.bordered)
        }
        .modifier(GlassPanel())
    }

    private var completedView: some View {
        VStack(spacing: 16) {
            Text("Quiz Complete")
                .font(.largeTitle.bold())
                .foregroundStyle(Theme.titleText)

            if let winner = sortedPlayersByScore().first {
                Text("Winner: \(winner.name) (\(winner.score) pts)")
                    .font(.headline)
                    .foregroundStyle(Theme.accent)
            }

            List {
                ForEach(sortedPlayersByScore()) { player in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(player.name)
                                .foregroundStyle(Theme.bodyText)
                            Spacer()
                            Text("\(player.score) pts")
                                .foregroundStyle(Theme.accent)
                        }
                        Text("Ratio: \(ratioText(correct: player.correctAnswers, incorrect: player.incorrectAnswers))")
                            .font(.caption)
                            .foregroundStyle(Theme.subtleText)
                        if let personalBest = personalBestMessages[normalizedName(player.name)] {
                            Text(personalBest)
                                .font(.caption)
                                .foregroundStyle(Theme.success)
                        }
                    }
                    .listRowBackground(Color.white.opacity(0.75))
                }
            }
            .listStyle(.automatic)

            Button("Play Again") {
                resetToSetup()
            }
            .buttonStyle(.borderedProminent)
        }
        .modifier(GlassPanel())
    }

    private var themeBackground: some View {
        LinearGradient(
            colors: [Theme.backgroundTop, Theme.backgroundMid, Theme.backgroundBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    private func infoChip(text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule(style: .continuous)
                    .fill(color)
            )
    }

    private var currentPlayer: Player? {
        guard players.indices.contains(currentPlayerIndex) else {
            return nil
        }
        return players[currentPlayerIndex]
    }

    private var allTimeLeaderboard: [PlayerProfileEntity] {
        playerProfiles.sorted { lhs, rhs in
            if lhs.totalPoints == rhs.totalPoints {
                if lhs.gamesPlayed == rhs.gamesPlayed {
                    return lhs.name < rhs.name
                }
                return lhs.gamesPlayed > rhs.gamesPlayed
            }
            return lhs.totalPoints > rhs.totalPoints
        }
    }

    private var savedPlayerNames: [String] {
        allTimeLeaderboard.map(\.name)
    }

    private func startGame() {
        stopTimer()
        stopSpeaking()

        players = (0..<numberOfPlayers).map { index in
            let trimmed = playerNameInputs[index].trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = "Player \(index + 1)"
            return Player(
                name: trimmed.isEmpty ? fallback : trimmed,
                score: 0,
                correctAnswers: 0,
                incorrectAnswers: 0
            )
        }
        didUserRequestEndQuiz = false
        hasSavedCurrentGameScores = false
        personalBestMessages = [:]
        currentPlayerIndex = 0

        remainingQuestions = fetchQuestionsFromDatabase(
            subject: selectedSubject,
            difficulty: selectedDifficulty
        ).shuffled()
        questionsAsked = 0

        guard !remainingQuestions.isEmpty else {
            feedbackTitle = "No Questions Found"
            feedbackMessage = "Add questions for \(selectedSubject.rawValue) - \(selectedDifficulty.rawValue)."
            shouldAutoContinueFeedback = false
            gamePhase = .feedback
            return
        }

        loadNextQuestion()
    }

    private func loadNextQuestion() {
        stopTimer()
        stopSpeaking()
        stopVoiceRecognition()
        cancelPendingVoiceStart()

        if remainingQuestions.isEmpty {
            remainingQuestions = fetchQuestionsFromDatabase(
                subject: selectedSubject,
                difficulty: selectedDifficulty
            ).shuffled()
        }

        guard !remainingQuestions.isEmpty else {
            feedbackTitle = "No Questions Found"
            feedbackMessage = "Add questions for \(selectedSubject.rawValue) - \(selectedDifficulty.rawValue)."
            shouldAutoContinueFeedback = false
            gamePhase = .feedback
            return
        }

        currentQuestion = remainingQuestions.removeFirst()
        questionsAsked += 1
        secondsRemaining = selectedTimeLimit
        gamePhase = .question
        startTimer()

        if isCarModeEnabled, let question = currentQuestion {
            speakQuestion(question)
        } else {
            stopVoiceRecognition()
        }
    }

    private func submitAnswer(selectedIndex: Int?) {
        stopTimer()
        stopVoiceRecognition()
        cancelPendingVoiceStart()

        guard let question = currentQuestion else {
            return
        }

        let isCorrect = selectedIndex == question.correctIndex
        if players.indices.contains(currentPlayerIndex) {
            if isCorrect {
                players[currentPlayerIndex].score += 5
                players[currentPlayerIndex].correctAnswers += 1
            } else {
                players[currentPlayerIndex].incorrectAnswers += 1
            }
        }

        feedbackTitle = isCorrect ? "Correct" : "Incorrect"
        let correctAnswer = question.options[question.correctIndex]

        if selectedIndex != nil {
            feedbackMessage = "Correct answer: \(correctAnswer)."
        } else {
            feedbackMessage = "Time is up. Correct answer: \(correctAnswer)."
        }

        shouldAutoContinueFeedback = true
        gamePhase = .feedback

        if isCarModeEnabled {
            speakFeedback(
                isCorrect: isCorrect,
                correctAnswer: correctAnswer
            )
        }
    }

    private func continueAfterFeedback() {
        stopSpeaking()
        stopVoiceRecognition()
        cancelPendingVoiceStart()
        stopFeedbackTimer()
        shouldAutoContinueFeedback = false

        if players.count > 1 {
            currentPlayerIndex = (currentPlayerIndex + 1) % players.count
        }

        loadNextQuestion()
    }

    private func endQuiz() {
        stopTimer()
        stopFeedbackTimer()
        stopSpeaking()
        stopVoiceRecognition()
        cancelPendingVoiceStart()
        persistCurrentGameScoresIfNeeded()
        shouldAutoContinueFeedback = false
        didUserRequestEndQuiz = true
        gamePhase = .completed
    }

    private func persistCurrentGameScoresIfNeeded() {
        guard !hasSavedCurrentGameScores else {
            return
        }
        hasSavedCurrentGameScores = true
        personalBestMessages = [:]

        for player in players {
            let trimmedName = player.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty else {
                continue
            }

            let normalized = normalizedName(trimmedName)
            let descriptor = FetchDescriptor<PlayerProfileEntity>(
                predicate: #Predicate { profile in
                    profile.normalizedName == normalized
                }
            )

            if let existing = try? modelContext.fetch(descriptor).first {
                let previousBest = existing.bestScore
                existing.name = trimmedName
                existing.normalizedName = normalized
                existing.totalPoints += player.score
                existing.totalCorrectAnswers += player.correctAnswers
                existing.totalIncorrectAnswers += player.incorrectAnswers
                existing.gamesPlayed += 1
                if player.score > previousBest {
                    existing.bestScore = player.score
                    existing.bestCorrectAnswers = player.correctAnswers
                    existing.bestIncorrectAnswers = player.incorrectAnswers
                    personalBestMessages[normalized] = "New personal best: \(player.score) pts (\(ratioText(correct: player.correctAnswers, incorrect: player.incorrectAnswers)))"
                }
                existing.lastPlayedAt = .now
            } else {
                modelContext.insert(
                    PlayerProfileEntity(
                        name: trimmedName,
                        totalPoints: player.score,
                        totalCorrectAnswers: player.correctAnswers,
                        totalIncorrectAnswers: player.incorrectAnswers,
                        gamesPlayed: 1,
                        bestScore: player.score,
                        bestCorrectAnswers: player.correctAnswers,
                        bestIncorrectAnswers: player.incorrectAnswers,
                        lastPlayedAt: .now
                    )
                )
            }
        }

        try? modelContext.save()
    }

    private func startFeedbackTimer() {
        stopFeedbackTimer()
        feedbackCountdownRemaining = 3
        feedbackProgress = 0

        var elapsed: Double = 0
        let total: Double = 3
        feedbackTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            if isCarModeEnabled, speechSynthesizer.isSpeaking {
                return
            }

            elapsed += 0.1
            feedbackProgress = min(elapsed / total, 1)
            feedbackCountdownRemaining = max(Int(ceil(total - elapsed)), 0)

            if elapsed >= total {
                stopFeedbackTimer()
                continueAfterFeedback()
            }
        }
    }

    private func stopFeedbackTimer() {
        feedbackTimer?.invalidate()
        feedbackTimer = nil
        if !shouldAutoContinueFeedback {
            feedbackProgress = 1
            feedbackCountdownRemaining = 3
        }
    }

    private func startTimer() {
        stopTimer()

        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            if isCarModeEnabled, isVoiceAnswerModeEnabled,
               (speechSynthesizer.isSpeaking || pendingVoiceStartWorkItem != nil) {
                return
            }

            if secondsRemaining > 0 {
                secondsRemaining -= 1
            }

            if secondsRemaining <= 0 {
                submitAnswer(selectedIndex: nil)
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func speakQuestion(_ question: QuizQuestion) {
        stopSpeaking()
        stopVoiceRecognition()
        cancelPendingVoiceStart()

        let optionsText = question.options.enumerated().map { index, option in
            "Option \(index + 1): \(option)"
        }.joined(separator: ". ")

        let text = "Question \(questionsAsked). \(question.prompt). \(optionsText)."
        speechSynthesizer.speak(naturalUtterance(text: text, mode: .question))

        if isCarModeEnabled, isVoiceAnswerModeEnabled {
            scheduleVoiceListeningAfterSpeech()
        }
    }

    private func speakFeedback(isCorrect: Bool, correctAnswer: String) {
        stopSpeaking()

        let message = isCorrect
            ? "Correct answer."
            : "Incorrect. Correct answer is \(correctAnswer)."
        speechSynthesizer.speak(naturalUtterance(text: message, mode: .feedback))
    }

    private func naturalUtterance(text: String, mode: SpeechMode) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = preferredHumanLikeVoice()
        utterance.volume = 1.0
        utterance.preUtteranceDelay = 0.06
        utterance.postUtteranceDelay = 0.08

        switch mode {
        case .question:
            utterance.rate = 0.44
            utterance.pitchMultiplier = 0.96
        case .feedback:
            utterance.rate = 0.43
            utterance.pitchMultiplier = 0.98
        }

        return utterance
    }

    private func preferredHumanLikeVoice() -> AVSpeechSynthesisVoice? {
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix("en")
        }

        if let premium = candidates.first(where: { $0.quality == .premium }) {
            return premium
        }
        if let enhanced = candidates.first(where: { $0.quality == .enhanced }) {
            return enhanced
        }

        return AVSpeechSynthesisVoice(language: "en-US")
    }

    private enum SpeechMode {
        case question
        case feedback
    }

    private func stopSpeaking() {
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func requestVoicePermissions() {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                switch status {
                case .authorized:
                    AVCaptureDevice.requestAccess(for: .audio) { granted in
                        DispatchQueue.main.async {
                            if granted {
                                voiceStatusMessage = "Voice mode ready."
                            } else {
                                isVoiceAnswerModeEnabled = false
                                voiceStatusMessage = "Microphone permission is required for voice answers."
                            }
                        }
                    }
                case .denied, .restricted, .notDetermined:
                    isVoiceAnswerModeEnabled = false
                    voiceStatusMessage = "Speech permission is required for voice answers."
                @unknown default:
                    isVoiceAnswerModeEnabled = false
                    voiceStatusMessage = "Speech recognition is unavailable."
                }
            }
        }
    }

    private func scheduleVoiceListeningAfterSpeech() {
        cancelPendingVoiceStart()
        voiceStatusMessage = "Waiting for question audio to finish..."
        let workItem = DispatchWorkItem {
            pollAndStartVoiceRecognition()
        }
        pendingVoiceStartWorkItem = workItem
        DispatchQueue.main.async(execute: workItem)
    }

    private func pollAndStartVoiceRecognition() {
        guard isCarModeEnabled, isVoiceAnswerModeEnabled, gamePhase == .question else {
            cancelPendingVoiceStart()
            return
        }

        if speechSynthesizer.isSpeaking {
            let workItem = DispatchWorkItem {
                pollAndStartVoiceRecognition()
            }
            pendingVoiceStartWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: workItem)
            return
        }

        pendingVoiceStartWorkItem = nil
        startVoiceRecognition()
    }

    private func cancelPendingVoiceStart() {
        pendingVoiceStartWorkItem?.cancel()
        pendingVoiceStartWorkItem = nil
    }

    private func startVoiceRecognition() {
        guard isCarModeEnabled, isVoiceAnswerModeEnabled, gamePhase == .question else {
            return
        }
        guard recognitionTask == nil else {
            return
        }

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            recognitionRequest = request

            let inputNode = audioEngine.inputNode
            inputNode.removeTap(onBus: 0)
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }

            audioEngine.prepare()
            try audioEngine.start()
            isListeningForVoiceAnswer = true
            voiceStatusMessage = "Listening... say Option 1, 2, 3, or 4."

            recognitionTask = speechRecognizer?.recognitionTask(with: request) { result, error in
                if let result {
                    processVoiceTranscript(result.bestTranscription.formattedString)
                }

                if error != nil {
                    stopVoiceRecognition()
                }
            }
        } catch {
            stopVoiceRecognition()
            voiceStatusMessage = "Could not start voice listening."
        }
    }

    private func stopVoiceRecognition() {
        isListeningForVoiceAnswer = false
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil

        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
    }

    private func processVoiceTranscript(_ transcript: String) {
        guard gamePhase == .question, let question = currentQuestion else {
            return
        }

        let lowercased = transcript.lowercased()
        guard let selectedIndex = parseOptionIndex(from: lowercased) else {
            return
        }
        guard question.options.indices.contains(selectedIndex) else {
            return
        }

        stopVoiceRecognition()
        submitAnswer(selectedIndex: selectedIndex)
    }

    private func parseOptionIndex(from text: String) -> Int? {
        let patterns: [(String, Int)] = [
            ("option 1", 0), ("option one", 0), (" one", 0), ("1", 0),
            ("option 2", 1), ("option two", 1), (" two", 1), ("2", 1),
            ("option 3", 2), ("option three", 2), (" three", 2), ("3", 2),
            ("option 4", 3), ("option four", 3), (" four", 3), ("4", 3)
        ]

        for (pattern, index) in patterns {
            if text.contains(pattern) {
                return index
            }
        }
        return nil
    }

    private func sortedPlayersByScore() -> [Player] {
        players.sorted { lhs, rhs in
            if lhs.score == rhs.score {
                return lhs.name < rhs.name
            }
            return lhs.score > rhs.score
        }
    }

    private func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func ratioText(correct: Int, incorrect: Int) -> String {
        "\(correct):\(incorrect)"
    }

    private func syncQuestionBankWithSeedIfNeeded() {
        let countDescriptor = FetchDescriptor<QuizQuestionEntity>()
        let existingCount = (try? modelContext.fetchCount(countDescriptor)) ?? 0
        let seedPayload = loadSeedPayloadFromBundle()
        let savedSignature = UserDefaults.standard.string(forKey: seedSignatureKey) ?? ""
        let shouldReseed = existingCount == 0 || savedSignature != seedPayload.signature

        guard shouldReseed else {
            return
        }

        replaceQuestionBank(with: seedPayload.questions)
        UserDefaults.standard.set(seedPayload.signature, forKey: seedSignatureKey)
    }

    private func reloadQuestionBank() {
        stopTimer()
        stopFeedbackTimer()
        stopSpeaking()
        stopVoiceRecognition()
        cancelPendingVoiceStart()
        let seedPayload = loadSeedPayloadFromBundle()
        replaceQuestionBank(with: seedPayload.questions)
        UserDefaults.standard.set(seedPayload.signature, forKey: seedSignatureKey)
        resetToSetup()
        feedbackTitle = "Question Bank Reloaded"
        feedbackMessage = "Questions were reloaded from QuestionsSeed.json."
        shouldAutoContinueFeedback = false
        gamePhase = .feedback
    }

    private func replaceQuestionBank(with questions: [QuizQuestion]) {
        let descriptor = FetchDescriptor<QuizQuestionEntity>()
        let existingQuestions = (try? modelContext.fetch(descriptor)) ?? []
        for question in existingQuestions {
            modelContext.delete(question)
        }

        for question in questions {
            guard question.options.count == 4 else {
                continue
            }

            modelContext.insert(
                QuizQuestionEntity(
                    subject: question.subject.rawValue,
                    difficulty: question.difficulty.rawValue,
                    prompt: question.prompt,
                    explanation: question.explanation,
                    option1: question.options[0],
                    option2: question.options[1],
                    option3: question.options[2],
                    option4: question.options[3],
                    correctIndex: question.correctIndex
                )
            )
        }

        do {
            try modelContext.save()
        } catch {
            feedbackTitle = "Database Error"
            feedbackMessage = "Failed to seed question bank."
            shouldAutoContinueFeedback = false
            gamePhase = .feedback
        }
    }

    private func fetchQuestionsFromDatabase(subject: QuizSubject, difficulty: QuizDifficulty) -> [QuizQuestion] {
        let difficultyRaw = difficulty.rawValue

        let descriptor: FetchDescriptor<QuizQuestionEntity>
        if subject == .mixed {
            descriptor = FetchDescriptor<QuizQuestionEntity>(
                predicate: #Predicate { question in
                    question.difficulty == difficultyRaw
                }
            )
        } else {
            let subjectRaw = subject.rawValue
            descriptor = FetchDescriptor<QuizQuestionEntity>(
                predicate: #Predicate { question in
                    question.subject == subjectRaw && question.difficulty == difficultyRaw
                }
            )
        }

        let entities = (try? modelContext.fetch(descriptor)) ?? []
        return entities.compactMap { entity in
            guard
                let mappedSubject = QuizSubject(rawValue: entity.subject),
                let mappedDifficulty = QuizDifficulty(rawValue: entity.difficulty)
            else {
                return nil
            }

            return QuizQuestion(
                subject: mappedSubject,
                difficulty: mappedDifficulty,
                prompt: entity.prompt,
                explanation: entity.explanation,
                options: [entity.option1, entity.option2, entity.option3, entity.option4],
                correctIndex: entity.correctIndex
            )
        }
    }

    private func loadSeedPayloadFromBundle() -> SeedPayload {
        guard let fileURL = Bundle.main.url(forResource: "QuestionsSeed", withExtension: "json") else {
            return SeedPayload(questions: QuestionBank.questions, signature: "fallback-v1")
        }

        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode([SeedQuestion].self, from: data)
            let mapped = decoded.compactMap { question -> QuizQuestion? in
                guard
                    let subject = QuizSubject(rawValue: question.subject),
                    let difficulty = QuizDifficulty(rawValue: question.difficulty),
                    question.options.count == 4,
                    question.options.indices.contains(question.correctIndex)
                else {
                    return nil
                }

                return QuizQuestion(
                    subject: subject,
                    difficulty: difficulty,
                    prompt: question.prompt,
                    explanation: question.explanation ?? "",
                    options: question.options,
                    correctIndex: question.correctIndex
                )
            }

            guard !mapped.isEmpty else {
                return SeedPayload(questions: QuestionBank.questions, signature: "fallback-v1")
            }

            let signature = SHA256.hash(data: data).compactMap { String(format: "%02x", $0) }.joined()
            return SeedPayload(questions: mapped, signature: signature)
        } catch {
            return SeedPayload(questions: QuestionBank.questions, signature: "fallback-v1")
        }
    }

    private func resetToSetup() {
        stopTimer()
        stopFeedbackTimer()
        stopSpeaking()
        stopVoiceRecognition()
        cancelPendingVoiceStart()

        gamePhase = .setup
        selectedSubject = .mixed
        selectedDifficulty = .medium
        selectedTimeLimit = 15
        numberOfPlayers = 2
        playerNameInputs = ["", "", "", ""]
        isCarModeEnabled = false
        hasSavedCurrentGameScores = false
        personalBestMessages = [:]
        shouldAutoContinueFeedback = false
        didUserRequestEndQuiz = false
        players = []
        currentPlayerIndex = 0
        currentQuestion = nil
        remainingQuestions = []
        questionsAsked = 0
        feedbackTitle = ""
        feedbackMessage = ""
    }
}

private enum Theme {
    static let backgroundTop = Color(red: 0.95, green: 0.97, blue: 0.99)
    static let backgroundMid = Color(red: 0.84, green: 0.91, blue: 0.97)
    static let backgroundBottom = Color(red: 0.70, green: 0.84, blue: 0.95)
    static let accent = Color(red: 0.00, green: 0.46, blue: 0.62)
    static let titleText = Color(red: 0.08, green: 0.20, blue: 0.32)
    static let bodyText = Color(red: 0.15, green: 0.26, blue: 0.36)
    static let subtleText = Color(red: 0.23, green: 0.33, blue: 0.44)
    static let subjectChip = Color(red: 0.10, green: 0.45, blue: 0.70)
    static let difficultyChip = Color(red: 0.27, green: 0.54, blue: 0.34)
    static let timerChip = Color(red: 0.64, green: 0.38, blue: 0.15)
    static let calloutBackground = Color.white.opacity(0.72)
    static let success = Color(red: 0.10, green: 0.56, blue: 0.30)
    static let warning = Color(red: 0.75, green: 0.25, blue: 0.22)
    static let feedbackProgressStart = Color(red: 0.99, green: 0.62, blue: 0.22)
    static let feedbackProgressEnd = Color(red: 0.16, green: 0.71, blue: 0.46)

    static func optionBackground(for index: Int) -> Color {
        let colors: [Color] = [
            Color(red: 0.85, green: 0.93, blue: 0.99),
            Color(red: 0.86, green: 0.96, blue: 0.91),
            Color(red: 0.99, green: 0.93, blue: 0.84),
            Color(red: 0.95, green: 0.89, blue: 0.97)
        ]
        return colors[index % colors.count]
    }
}

private struct GlassPanel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white.opacity(0.58))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.65), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.08), radius: 12, x: 0, y: 8)
    }
}

private enum GamePhase {
    case setup
    case leaderboard
    case question
    case feedback
    case completed
}

private enum QuizSubject: String, CaseIterable, Identifiable {
    case mixed = "Mixed"
    case science = "Science"
    case history = "History"
    case sports = "Sports"

    var id: String { rawValue }
}

private enum QuizDifficulty: String, CaseIterable, Identifiable {
    case easy = "Easy"
    case medium = "Medium"
    case hard = "Hard"

    var id: String { rawValue }
}

private struct Player: Identifiable {
    let id = UUID()
    let name: String
    var score: Int
    var correctAnswers: Int
    var incorrectAnswers: Int
}

private struct QuizQuestion: Identifiable {
    let id = UUID()
    let subject: QuizSubject
    let difficulty: QuizDifficulty
    let prompt: String
    let explanation: String
    let options: [String]
    let correctIndex: Int

    init(
        subject: QuizSubject,
        difficulty: QuizDifficulty,
        prompt: String,
        explanation: String = "",
        options: [String],
        correctIndex: Int
    ) {
        self.subject = subject
        self.difficulty = difficulty
        self.prompt = prompt
        self.explanation = explanation
        self.options = options
        self.correctIndex = correctIndex
    }
}

private struct SeedQuestion: Decodable {
    let subject: String
    let difficulty: String
    let prompt: String
    let explanation: String?
    let options: [String]
    let correctIndex: Int
}

private struct SeedPayload {
    let questions: [QuizQuestion]
    let signature: String
}

private enum QuestionBank {
    static let questions: [QuizQuestion] = [
        QuizQuestion(
            subject: .science,
            difficulty: .easy,
            prompt: "What planet is known as the Red Planet?",
            options: ["Mars", "Venus", "Jupiter", "Mercury"],
            correctIndex: 0
        ),
        QuizQuestion(
            subject: .science,
            difficulty: .easy,
            prompt: "What gas do plants absorb from the atmosphere?",
            options: ["Oxygen", "Carbon dioxide", "Nitrogen", "Hydrogen"],
            correctIndex: 1
        ),
        QuizQuestion(
            subject: .science,
            difficulty: .medium,
            prompt: "What is the chemical symbol for sodium?",
            options: ["S", "So", "Na", "Sn"],
            correctIndex: 2
        ),
        QuizQuestion(
            subject: .science,
            difficulty: .medium,
            prompt: "What part of the cell contains genetic material?",
            options: ["Nucleus", "Membrane", "Ribosome", "Cytoplasm"],
            correctIndex: 0
        ),
        QuizQuestion(
            subject: .science,
            difficulty: .hard,
            prompt: "Which law relates pressure and volume of a gas at constant temperature?",
            options: ["Boyle's Law", "Ohm's Law", "Hooke's Law", "Snell's Law"],
            correctIndex: 0
        ),
        QuizQuestion(
            subject: .science,
            difficulty: .hard,
            prompt: "What is the powerhouse of the cell?",
            options: ["Nucleus", "Mitochondrion", "Golgi apparatus", "Lysosome"],
            correctIndex: 1
        ),

        QuizQuestion(
            subject: .history,
            difficulty: .easy,
            prompt: "Who was the first President of the United States?",
            options: ["George Washington", "John Adams", "Thomas Jefferson", "Abraham Lincoln"],
            correctIndex: 0
        ),
        QuizQuestion(
            subject: .history,
            difficulty: .easy,
            prompt: "In which country were the pyramids built?",
            options: ["Mexico", "Greece", "Egypt", "Peru"],
            correctIndex: 2
        ),
        QuizQuestion(
            subject: .history,
            difficulty: .medium,
            prompt: "Which war was fought between the North and South regions in the United States?",
            options: ["World War I", "Civil War", "Revolutionary War", "War of 1812"],
            correctIndex: 1
        ),
        QuizQuestion(
            subject: .history,
            difficulty: .medium,
            prompt: "Who wrote the Declaration of Independence?",
            options: ["Benjamin Franklin", "George Washington", "Thomas Jefferson", "James Madison"],
            correctIndex: 2
        ),
        QuizQuestion(
            subject: .history,
            difficulty: .hard,
            prompt: "The Byzantine Empire was centered around which city?",
            options: ["Athens", "Rome", "Constantinople", "Alexandria"],
            correctIndex: 2
        ),
        QuizQuestion(
            subject: .history,
            difficulty: .hard,
            prompt: "The Magna Carta was signed in which year?",
            options: ["1066", "1215", "1492", "1776"],
            correctIndex: 1
        ),

        QuizQuestion(
            subject: .sports,
            difficulty: .easy,
            prompt: "How many players are on the field for one soccer team during play?",
            options: ["9", "10", "11", "12"],
            correctIndex: 2
        ),
        QuizQuestion(
            subject: .sports,
            difficulty: .easy,
            prompt: "Which sport uses a bat, ball, and bases?",
            options: ["Cricket", "Baseball", "Tennis", "Golf"],
            correctIndex: 1
        ),
        QuizQuestion(
            subject: .sports,
            difficulty: .medium,
            prompt: "How many points is a touchdown worth in American football before the extra point?",
            options: ["3", "5", "6", "7"],
            correctIndex: 2
        ),
        QuizQuestion(
            subject: .sports,
            difficulty: .medium,
            prompt: "In tennis, what is the term for zero points?",
            options: ["Blank", "Nil", "Love", "Drop"],
            correctIndex: 2
        ),
        QuizQuestion(
            subject: .sports,
            difficulty: .hard,
            prompt: "In which year were women first allowed to compete in Olympic marathon events?",
            options: ["1972", "1984", "1992", "2000"],
            correctIndex: 1
        ),
        QuizQuestion(
            subject: .sports,
            difficulty: .hard,
            prompt: "What is the maximum break in snooker?",
            options: ["147", "155", "167", "180"],
            correctIndex: 0
        )
    ]
}

#Preview {
    ContentView()
        .modelContainer(for: [QuizQuestionEntity.self, PlayerProfileEntity.self], inMemory: true)
}
