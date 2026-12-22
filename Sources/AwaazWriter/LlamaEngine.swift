import Foundation
import llama
import os

// ADR 0020 D8
final class LlamaEngine: WriterEngine {
    // ADR 0020 D7
    private static let quiet: Void = {
        setenv("GGML_METAL_NO_RESIDENCY", "1", 1)
        llama_log_set(
            { level, text, _ in
                guard level == GGML_LOG_LEVEL_ERROR, let text else { return }
                Log.writer.error("llama.cpp: \(String(cString: text))")
            }, nil)
    }()

    private static let started: Void = llama_backend_init()

    private let model: OpaquePointer
    private let context: OpaquePointer
    private let vocabulary: OpaquePointer
    private let sampler: UnsafeMutablePointer<llama_sampler>
    private let batch: OpaquePointer
    private var position: Int32 = 0

    init(file: URL) throws {
        _ = Self.quiet
        let path = file.path(percentEncoded: false)
        // ADR 0020 D10
        guard let header = gguf_init_from_file(path, gguf_init_params(no_alloc: true, ctx: nil))
        else { throw WriterModelError.notLoaded }
        gguf_free(header)
        _ = Self.started
        var loading = llama_model_default_params()
        // ADR 0020 D8
        loading.lazy_mode = LLAMA_LAZY_MODE_ON
        guard let model = llama_model_load_from_file(path, loading) else {
            throw WriterModelError.notLoaded
        }
        var running = llama_context_default_params()
        running.n_ctx = 4096
        guard let context = llama_init_from_model(model, running) else {
            llama_model_free(model)
            throw WriterModelError.notLoaded
        }
        self.model = model
        self.context = context
        vocabulary = llama_model_get_vocab(model)
        sampler = llama_sampler_init_greedy()
        batch = llama_batch_ext_init(context)
        // ADR 0020 D9
        for control in [PromptPiece.opening, PromptPiece.closing] {
            let ids = try tokens(of: control, first: false, control: true)
            guard ids.count == 1 else { throw WriterModelError.notLoaded }
        }
    }

    deinit {
        llama_batch_ext_free(batch)
        llama_sampler_free(sampler)
        llama_free(context)
        llama_model_free(model)
    }

    var contextSize: Int { Int(llama_n_ctx(context)) }

    func tokens(of prompt: [PromptPiece]) throws -> [Int32] {
        var ids: [Int32] = []
        for piece in prompt {
            switch piece {
            case .control(let text): ids += try tokens(of: text, first: ids.isEmpty, control: true)
            case .text(let text): ids += try tokens(of: text, first: ids.isEmpty, control: false)
            }
        }
        return ids
    }

    private func tokens(of text: String, first: Bool, control: Bool) throws -> [Int32] {
        let bytes = Int32(text.utf8.count)
        var ids = [Int32](repeating: 0, count: Int(bytes) + 8)
        let count = llama_tokenize(
            vocabulary, text, bytes, &ids, Int32(ids.count), first, control)
        guard count >= 0 else { throw WriterModelError.stopped(code: count) }
        return Array(ids.prefix(Int(count)))
    }

    func forget() {
        llama_synchronize(context)
        llama_memory_clear(llama_get_memory(context), true)
        position = 0
    }

    func read(_ tokens: ArraySlice<Int32>) throws {
        llama_batch_ext_clear(batch)
        for token in tokens {
            let index = llama_batch_ext_add_token(batch, 0, token)
            guard index >= 0 else { throw WriterModelError.stopped(code: index) }
            llama_batch_ext_set_pos(batch, index, &position)
            position += 1
        }
        llama_batch_ext_set_output_logits(batch, Int32(tokens.count) - 1, true)
        let status = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)
        guard status == 0 else { throw WriterModelError.stopped(code: status) }
    }

    func next() -> Int32? {
        let token = llama_sampler_sample(sampler, context, -1)
        return llama_vocab_is_eog(vocabulary, token) ? nil : token
    }

    func bytes(of token: Int32) -> [UInt8] {
        var piece = [CChar](repeating: 0, count: 256)
        let count = llama_token_to_piece(vocabulary, token, &piece, Int32(piece.count), 0, false)
        return piece.prefix(Int(max(count, 0))).map { UInt8(bitPattern: $0) }
    }
}
