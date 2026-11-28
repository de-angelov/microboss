export const greeting = "hello";
const message = greet;
const broken: string = 42;

export function App() {
    return <h1>{message}</h1>;
}
